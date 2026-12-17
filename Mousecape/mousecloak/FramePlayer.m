//
//  Compiled with ARC, unlike most of the core.
//

#import "FramePlayer.h"
#import <Cocoa/Cocoa.h>
#import <notify.h>
#import <sys/file.h>
#import "MCDefs.h"
#import "MCPrefs.h"
#import "apply.h"
#import "scale.h"

/// How long cursors must be left alone before loading them, how often to look for a long cursor to come on screen,
/// and how often to retry while another process is playing or the display is asleep.
static const NSTimeInterval MCSettleInterval = 0.5, MCWatchInterval = 0.1, MCRetryInterval = 3;
/// Nothing on screen changes faster than this.
static const NSTimeInterval MCShortestInterval = 1.0 / 60;
/// Marks each cursor with a tiny offset of its hot spot, in points, to recognize it when it is on screen.
static const CGFloat MCTagStep = 1.0 / 1024;

@interface PlayedCursor : NSObject {
@public
    NSString *identifier;
    /// The cape's name for it, which differs for alternate identifiers.
    NSString *source;
    /// Images for every resolution, by frame. Shared by cursors with the same artwork.
    NSArray<NSArray *> *frames;
    NSTimeInterval frameDuration;
    CGPoint hotSpot;
    CGSize size;
    NSUInteger shownFrame;
}
@end
@implementation PlayedCursor
@end

@implementation FramePlayer {
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    NSArray<PlayedCursor *> *_cursors;
    /// The file being played, to go back to what `applyCape` registered.
    NSString *_path;
    int _changeToken;
    /// The generation being played, and the last one seen.
    int64_t _generation, _seenGeneration;
    NSTimeInterval _start, _lastSleepCheck, _lastVisibleCheck;
    PlayedCursor *_visible;
    BOOL _asleep;
    int _lock;
}

+ (instancetype)sharedPlayer {
    static FramePlayer *player;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ player = [[FramePlayer alloc] init]; });
    return player;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.alexzielenski.mousecape.player", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
        _generation = _seenGeneration = -1;
        _lock = -1;
        _changeToken = NOTIFY_TOKEN_INVALID;
    }
    return self;
}

- (BOOL)isPlaying {
    __block BOOL playing;
    dispatch_sync(_queue, ^{ playing = self->_cursors.count > 0; });
    return playing;
}

- (void)start {
    dispatch_async(_queue, ^{
        if (self->_timer)
            return;
        self->_timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self->_queue);
        __weak FramePlayer *weakSelf = self;
        dispatch_source_set_event_handler(self->_timer, ^{ @autoreleasepool { [weakSelf tick]; } });
        [self scheduleAfter:0];
        dispatch_resume(self->_timer);
        // With nothing to play there is no timer at all, only this
        notify_register_dispatch(MCCursorsChangedNotification, &self->_changeToken, self->_queue, ^(int token) {
            FramePlayer *player = weakSelf;
            if (player && player->_timer && !player->_cursors.count)
                [player scheduleAfter:MCSettleInterval];
        });
    });
}

- (void)stop {
    dispatch_sync(_queue, ^{
        if (self->_timer)
            dispatch_source_cancel(self->_timer);
        self->_timer = nil;
        if (self->_changeToken != NOTIFY_TOKEN_INVALID)
            notify_cancel(self->_changeToken);
        self->_changeToken = NOTIFY_TOKEN_INVALID;
        // Only if nothing else has been applied in the meantime
        if (self->_cursors.count && self->_generation == MCCursorGeneration()) {
            NSDictionary *cape = [NSDictionary dictionaryWithContentsOfFile:self->_path];
            for (PlayedCursor *cursor in self->_cursors)
                applyCursorFromCape(cape, cursor->source, cursor->identifier);
        }
        [self unload];
        self->_generation = self->_seenGeneration = -1;
    });
}

- (void)scheduleAfter:(NSTimeInterval)delay {
    // One shot each time, since the next moment depends on what is on screen
    dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, delay >= MCWatchInterval ? 20 * NSEC_PER_MSEC : NSEC_PER_MSEC);
}

#pragma mark - Loading

- (NSString *)libraryFolder {
    return [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"Mousecape"];
}

/// The lock is released by the system when a process ends, however that happens.
- (BOOL)takeLock {
    if (_lock >= 0)
        return YES;
    int file = open([self.libraryFolder stringByAppendingPathComponent:@".player"].fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (file < 0)
        return NO;
    if (flock(file, LOCK_EX | LOCK_NB) != 0) {
        close(file);
        return NO;
    }
    _lock = file;
    return YES;
}

- (void)unload {
    _cursors = nil;
    _visible = nil;
    _path = nil;
    if (_lock >= 0)
        close(_lock);
    _lock = -1;
}

/// Cuts a stack of frames into separate images that don't keep the whole stack alive.
static NSArray *framesFromStack(CGImageRef stack, NSUInteger count) {
    size_t width = CGImageGetWidth(stack), height = CGImageGetHeight(stack) / count;
    NSMutableArray *frames = [NSMutableArray arrayWithCapacity:count];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = height ? CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast) : NULL;
    for (NSUInteger frame = 0; context && frame < count; frame++) {
        CGImageRef part = CGImageCreateWithImageInRect(stack, CGRectMake(0, frame * height, width, height));
        CGContextClearRect(context, CGRectMake(0, 0, width, height));
        CGContextDrawImage(context, CGRectMake(0, 0, width, height), part);
        CGImageRef image = CGBitmapContextCreateImage(context);
        if (image)
            [frames addObject:(__bridge_transfer id)image];
        CGImageRelease(part);
    }
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return frames.count == count ? frames : nil;
}

- (void)load {
    _cursors = nil;
    _visible = nil;
    MCSynchronizePreferences();
    NSString *applied = MCDefault(MCPreferencesAppliedCursorKey);
    NSNumber *enabled = MCDefault(MCPreferencesPlayAllFramesKey);
    // Saves reading the file when there is nothing in it to play, which is most of the time
    BOOL isLong = [MCDefault(MCPreferencesAppliedIsLongKey) boolValue];
    NSString *path = applied && isLong ? [[[self.libraryFolder stringByAppendingPathComponent:@"capes"] stringByAppendingPathComponent:applied] stringByAppendingPathExtension:@"cape"] : nil;
    NSDictionary *cape = path && (!enabled || enabled.boolValue) ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    NSNumber *plays = cape[MCCursorDictionaryPlaysAnimationKey];
    NSDictionary *cursors = cape[MCCursorDictionaryCursorsKey];
    if (!cape || (plays && !plays.boolValue))
        return [self unload];

    // Enlarged pointers need larger images; otherwise two resolutions cover every display
    CGFloat largestScale = MAX(cursorScale(), 1) * 2;
    NSMutableArray<PlayedCursor *> *played = [NSMutableArray array];
    NSMutableDictionary<NSData *, NSArray *> *known = [NSMutableDictionary dictionary];

    for (NSString *key in cursors) @autoreleasepool {
        NSUInteger count = [cursors[key][MCCursorDictionaryFrameCountKey] unsignedIntegerValue];
        if (count <= MCMaximumRegisteredFrames || count > MCMaximumStoredFrames)
            continue;

        CGPoint hotSpot;
        CGSize size;
        NSData *artwork = [cursors[key][MCCursorDictionaryRepresentationsKey] firstObject];
        NSArray *stacks = imagesForPlayback(cape, key, &hotSpot, &size);
        // Mirrored and plain versions of the same artwork differ
        NSMutableData *signature = [artwork mutableCopy];
        BOOL pointer = MCCursorIsPointer(key);
        [signature appendBytes:&pointer length:sizeof(pointer)];

        NSArray *frames = known[signature];
        if (!frames) {
            NSMutableArray *byScale = [NSMutableArray array];
            for (id stack in stacks) {
                CGFloat scale = CGImageGetWidth((__bridge CGImageRef)stack) / MAX(size.width, 1);
                if (byScale.count && scale > largestScale * 1.3)
                    continue;
                NSArray *parts = framesFromStack((__bridge CGImageRef)stack, count);
                if (parts)
                    [byScale addObject:parts];
            }
            if (!byScale.count)
                continue;
            NSMutableArray *byFrame = [NSMutableArray arrayWithCapacity:count];
            for (NSUInteger frame = 0; frame < count; frame++) {
                NSMutableArray *images = [NSMutableArray array];
                for (NSArray *parts in byScale)
                    [images addObject:parts[frame]];
                [byFrame addObject:images];
            }
            frames = known[signature] = byFrame;
        }

        NSString *alternate = alternateIdentifierForCursor(key);
        for (NSString *identifier in alternate && !cursors[alternate] ? @[ key, alternate ] : @[ key ]) {
            PlayedCursor *cursor = [[PlayedCursor alloc] init];
            cursor->identifier = identifier;
            cursor->source = key;
            cursor->frames = frames;
            cursor->frameDuration = MAX([cursors[key][MCCursorDictionaryFrameDuratiomKey] doubleValue], 0.01);
            CGFloat tag = (played.count + 1) * MCTagStep;
            cursor->hotSpot = CGPointMake(hotSpot.x > size.width / 2 ? hotSpot.x - tag : hotSpot.x + tag, hotSpot.y);
            cursor->size = size;
            cursor->shownFrame = NSNotFound;
            [played addObject:cursor];
        }
    }
    if (!played.count)
        return [self unload];

    _path = path;
    _cursors = played;
    _start = NSProcessInfo.processInfo.systemUptime;
    // The first registration adds the marks by which the cursors are recognized
    for (PlayedCursor *cursor in _cursors)
        [self show:0 of:cursor];
}

#pragma mark - Playing

- (void)show:(NSUInteger)frame of:(PlayedCursor *)cursor {
    if (cursor->shownFrame == frame)
        return;
    int seed = 0;
    CGSRegisterCursorWithImages(CGSMainConnectionID(), (char *)cursor->identifier.UTF8String, true, true, cursor->size, cursor->hotSpot,
                                1, 1, (__bridge CFArrayRef)cursor->frames[frame], &seed);
    cursor->shownFrame = frame;
}

/// The played cursor that is on screen, if one is.
- (PlayedCursor *)visibleCursor {
    CGSize size;
    CGPoint hotSpot;
    NSUInteger count;
    CGFloat duration;
    CFArrayRef images = NULL;
    CGError error = CGSCopyRegisteredCursorImages(CGSMainConnectionID(), "com.apple.coregraphics.GlobalCurrent", &size, &hotSpot, &count, &duration, &images);
    if (images)
        CFRelease(images);
    if (error)
        return nil;
    for (PlayedCursor *cursor in _cursors) {
        if (fabs(cursor->hotSpot.x - hotSpot.x) < MCTagStep / 3 && fabs(cursor->hotSpot.y - hotSpot.y) < MCTagStep && CGSizeEqualToSize(cursor->size, size))
            return cursor;
    }
    return nil;
}

- (void)tick {
    if (!_timer)
        return;
    // Something is being applied or restored, here or in another process. Leave the cursors alone until it is done.
    int64_t generation = MCCursorGeneration();
    if (generation != _generation) {
        // Applying changes it at the beginning and the end, so wait until it has stayed the same for a while
        BOOL settled = generation == _seenGeneration;
        _seenGeneration = generation;
        _cursors = nil;
        if (!settled)
            return [self scheduleAfter:MCSettleInterval];
        if (![self takeLock])
            return [self scheduleAfter:MCRetryInterval];
        _generation = generation;
        @autoreleasepool { [self load]; }
        MCReleaseUnusedMemory();
        if (_cursors)
            [self scheduleAfter:0];
        return;
    }
    if (!_cursors.count)
        return;

    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now - _lastSleepCheck > 1) {
        _lastSleepCheck = now;
        _asleep = CGDisplayIsAsleep(CGMainDisplayID());
    }
    // Asking costs as much as showing a frame, so don't do it for every one
    if (_asleep) {
        _visible = nil;
    } else if (!_visible || now - _lastVisibleCheck >= MCWatchInterval) {
        _visible = [self visibleCursor];
        _lastVisibleCheck = now;
    }
    PlayedCursor *cursor = _visible;
    if (!cursor)
        return [self scheduleAfter:_asleep ? MCRetryInterval : MCWatchInterval];

    NSTimeInterval position = (now - _start) / cursor->frameDuration;
    [self show:(NSUInteger)position % cursor->frames.count of:cursor];
    NSTimeInterval untilNext = (floor(position) + 1 - position) * cursor->frameDuration;
    [self scheduleAfter:MAX(untilNext, MCShortestInterval)];
}

@end
