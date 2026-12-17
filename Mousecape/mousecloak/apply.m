//
//  apply.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "create.h"
#import "backup.h"
#import "restore.h"
#import "MCPrefs.h"
#import "NSBitmapImageRep+ColorSpace.h"

BOOL applyCursorForIdentifier(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *ident, NSUInteger repeatCount) {
    if (frameCount > MCMaximumRegisteredFrames || frameCount < 1) {
        MMLog(BOLD RED "Frame count of %s out of range [1...24]" RESET, ident.UTF8String);
        return NO;
    }

    char *idenfifier = (char *)ident.UTF8String;
    int seed = 0;
    CGError err = CGSRegisterCursorWithImages(CGSMainConnectionID(),
                                              idenfifier,
                                              true,
                                              true,
                                              size,
                                              hotSpot,
                                              frameCount,
                                              frameDuration,
                                              (__bridge CFArrayRef)images,
                                              &seed);
    
    return (err == kCGErrorSuccess);
}

/// The images to register for a cursor, mirrored for left-handed use if needed.
static NSArray *registrableImages(NSDictionary *cursor, NSString *identifier, BOOL restore, CGPoint *outHotSpot, CGSize *outSize) {
    BOOL lefty = MCFlag(MCPreferencesHandednessKey);
    BOOL pointer = MCCursorIsPointer(identifier);
    CGPoint hotSpot         = CGPointMake([cursor[MCCursorDictionaryHotSpotXKey] doubleValue],
                                          [cursor[MCCursorDictionaryHotSpotYKey] doubleValue]);
    CGSize size             = CGSizeMake([cursor[MCCursorDictionaryPointsWideKey] doubleValue],
                                         [cursor[MCCursorDictionaryPointsHighKey] doubleValue]);
    NSArray *reps           = cursor[MCCursorDictionaryRepresentationsKey];
    NSMutableArray *images  = [NSMutableArray array];

    if (lefty && !restore && pointer) {
        MMLog("Lefty mode for %s", identifier.UTF8String);
        hotSpot.x = size.width - hotSpot.x - 1;
    }

    for (id object in reps) {
        CFTypeID type = CFGetTypeID((__bridge CFTypeRef)object);
        NSBitmapImageRep *rep;
        if (type == CGImageGetTypeID()) {
            rep = [[[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)object] autorelease];
        } else {
            rep = [[[NSBitmapImageRep alloc] initWithData:object] autorelease];
        }
        rep = rep.retaggedSRGBSpace;

        if (!lefty || restore || !pointer) {
            // special case if array has a type of CGImage already there is no need to convert it
            if (type == CGImageGetTypeID()) {
                images[images.count] = object;
                continue;
            }
            
            images[images.count] = (__bridge id)[rep CGImage];
            
        } else {
            NSBitmapImageRep *newRep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                               pixelsWide:rep.pixelsWide
                                                                               pixelsHigh:rep.pixelsHigh
                                                                            bitsPerSample:8
                                                                          samplesPerPixel:4
                                                                                 hasAlpha:YES
                                                                                 isPlanar:NO
                                                                           colorSpaceName:NSCalibratedRGBColorSpace
                                                                              bytesPerRow:4 * rep.pixelsWide
                                                                             bitsPerPixel:32] autorelease];
            NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:newRep];
            [NSGraphicsContext saveGraphicsState];
            [NSGraphicsContext setCurrentContext:ctx];
            NSAffineTransform *transform = [NSAffineTransform transform];
            [transform translateXBy:rep.pixelsWide yBy:0];
            [transform scaleXBy:-1 yBy:1];
            [transform concat];

            [rep drawInRect:NSMakeRect(0, 0, rep.pixelsWide, rep.pixelsHigh)
                   fromRect:NSZeroRect
                  operation:NSCompositingOperationSourceOver
                   fraction:1.0
             respectFlipped:NO
                      hints:nil];
            [NSGraphicsContext restoreGraphicsState];
            images[images.count] = (__bridge id)[newRep CGImage];
        }
    }
    
    *outHotSpot = hotSpot;
    *outSize = size;
    return images;
}

BOOL applyCapeForIdentifier(NSDictionary *cursor, NSString *identifier, BOOL restore) {
    if (!cursor || !identifier) {
        NSLog(@"bad seed");
        return NO;
    }

    CGPoint hotSpot;
    CGSize size;
    NSArray *images = registrableImages(cursor, identifier, restore, &hotSpot, &size);
    return applyCursorForIdentifier([cursor[MCCursorDictionaryFrameCountKey] unsignedIntegerValue], [cursor[MCCursorDictionaryFrameDuratiomKey] doubleValue],
                                    hotSpot, size, images, identifier, 0);
}

/// Returns a cursor reduced to its first frame or to evenly spaced ones within a limit, and/or with a shadow
/// drawn under every frame. The length of the animation stays the same.
/// Frames are handled one at a time, because a shadow would otherwise spill into the next frame of the stack.
static NSDictionary *preparedCursor(NSDictionary *cursor, BOOL playsAnimation, BOOL shadow, NSUInteger limit) {
    NSUInteger frames = MAX([cursor[MCCursorDictionaryFrameCountKey] unsignedIntegerValue], 1);
    NSUInteger kept = playsAnimation ? MIN(frames, limit) : 1;
    if (!shadow && kept == frames)
        return cursor;

    CGFloat pointsWide = MAX([cursor[MCCursorDictionaryPointsWideKey] doubleValue], 1);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef shadowColor = CGColorCreateSRGB(0, 0, 0, 0.55);
    NSMutableArray *images = [NSMutableArray array];

    for (id object in cursor[MCCursorDictionaryRepresentationsKey]) {
        NSBitmapImageRep *rep = CFGetTypeID((CFTypeRef)object) == CGImageGetTypeID()
            ? [[[NSBitmapImageRep alloc] initWithCGImage:(CGImageRef)object] autorelease]
            : [[[NSBitmapImageRep alloc] initWithData:object] autorelease];
        CGImageRef source = rep.retaggedSRGBSpace.CGImage;
        if (!source)
            continue;

        size_t width = CGImageGetWidth(source), height = CGImageGetHeight(source) / frames;
        CGFloat scale = width / pointsWide;
        CGContextRef context = CGBitmapContextCreate(NULL, width, height * kept, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        if (!context)
            continue;

        for (NSUInteger frame = 0; frame < kept; frame++) {
            CGImageRef image = CGImageCreateWithImageInRect(source, CGRectMake(0, (playsAnimation ? frame * frames / kept : 0) * height, width, height));
            if (!image)
                continue;
            CGRect rect = CGRectMake(0, (kept - 1 - frame) * height, width, height);
            CGContextSaveGState(context);
            CGContextClipToRect(context, rect);
            if (shadow)
                CGContextSetShadowWithColor(context, CGSizeMake(0, -1.5 * scale), 2.5 * scale, shadowColor);
            CGContextDrawImage(context, rect, image);
            CGContextRestoreGState(context);
            CGImageRelease(image);
        }

        CGImageRef result = CGBitmapContextCreateImage(context);
        if (result) {
            [images addObject:(id)result];
            CGImageRelease(result);
        }
        CGContextRelease(context);
    }
    CGColorRelease(shadowColor);
    CGColorSpaceRelease(space);

    NSMutableDictionary *prepared = [[cursor mutableCopy] autorelease];
    prepared[MCCursorDictionaryFrameCountKey] = @(kept);
    if (playsAnimation)
        prepared[MCCursorDictionaryFrameDuratiomKey] = @([cursor[MCCursorDictionaryFrameDuratiomKey] doubleValue] * frames / kept);
    prepared[MCCursorDictionaryRepresentationsKey] = images;
    return prepared;
}

static BOOL capePlaysAnimation(NSDictionary *cape) {
    NSNumber *plays = cape[MCCursorDictionaryPlaysAnimationKey];
    return plays ? plays.boolValue : YES;
}

NSArray *imagesForPlayback(NSDictionary *cape, NSString *identifier, CGPoint *hotSpot, CGSize *size) {
    NSDictionary *cursor = preparedCursor(cape[MCCursorDictionaryCursorsKey][identifier], YES, MCFlag(MCPreferencesShadowKey), NSUIntegerMax);
    return registrableImages(cursor, identifier, NO, hotSpot, size);
}

BOOL applyCursorFromCape(NSDictionary *cape, NSString *key, NSString *identifier) {
    NSDictionary *cursor = cape[MCCursorDictionaryCursorsKey][key];
    return cursor && applyCapeForIdentifier(preparedCursor(cursor, capePlaysAnimation(cape), MCFlag(MCPreferencesShadowKey), MCMaximumRegisteredFrames), identifier, NO);
}

BOOL applyCape(NSDictionary *dictionary) {
    @autoreleasepool {
        NSDictionary *cursors = dictionary[MCCursorDictionaryCursorsKey];
        NSString *name = dictionary[MCCursorDictionaryCapeNameKey];
        NSNumber *version = dictionary[MCCursorDictionaryCapeVersionKey];
        
        resetAllCursors();
        backupAllCursors();
        
        MMLog("Applying cape: %s %.02f", name.UTF8String, version.floatValue);
        
        BOOL plays = capePlaysAnimation(dictionary);
        BOOL shadow = MCFlag(MCPreferencesShadowKey);

        BOOL isLong = NO;
        for (NSString *key in cursors) @autoreleasepool {
            if (plays && [cursors[key][MCCursorDictionaryFrameCountKey] unsignedIntegerValue] > MCMaximumRegisteredFrames)
                isLong = YES;
            NSDictionary *cape = preparedCursor(cursors[key], plays, shadow, MCMaximumRegisteredFrames);
            MMLog("Hooking for %s", key.UTF8String);
            
            BOOL success = applyCapeForIdentifier(cape, key, NO);

            NSString *alternate = alternateIdentifierForCursor(key);
            bool alternateExists = false;
            if (alternate)
                MCIsCursorRegistered(CGSMainConnectionID(), (char *)alternate.UTF8String, &alternateExists);
            // A cape can also set the alternate itself
            if (success && alternateExists && !cursors[alternate]) {
                MMLog("Hooking for %s", alternate.UTF8String);
                success = applyCapeForIdentifier(cape, alternate, NO);
            }
            if (!success) {
                MMLog(BOLD RED "Failed to hook identifier %s for some unknown reason. Bailing out..." RESET, key.UTF8String);
                return NO;
            }
        }
        
        MCSetDefault(@(isLong), MCPreferencesAppliedIsLongKey);
        MCSetDefault(dictionary[MCCursorDictionaryIdentifierKey], MCPreferencesAppliedCursorKey);
        MCSynchronizePreferences();
        MCCursorsWillChange();
        MCReleaseUnusedMemory();
        
        MMLog(BOLD GREEN "Applied %s successfully!" RESET, name.UTF8String);
        
        return YES;
    }
}

BOOL applyCapeAtPath(NSString *path) {
    NSDictionary *cape = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    if (cape)
        return applyCape(cape);
    MMLog(BOLD RED "Could not find valid file at %s to apply" RESET, path.UTF8String);
    return NO;
}
