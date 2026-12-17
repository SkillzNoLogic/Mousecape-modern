//
//  Compiled with ARC, unlike the shared core.
//

#import "HelperController.h"
#import "MCPrefs.h"
#import "apply.h"
#import "listen.h"
#import "FramePlayer.h"
#import "restore.h"
#import "MCDefs.h"

static const NSTimeInterval MCGuardInterval = 3;

@interface HelperController ()
@property (strong) NSStatusItem *statusItem;
@property (strong) NSTimer *guardTimer;
/// What the arrow looked like right after applying, to notice when it is replaced.
@property (copy) NSArray *expectedArrow;
@end

/// Applies a cape with the command line tool next to the app. Reading and converting a cape takes a lot of memory
/// that the system doesn't take back, and this process runs all day.
static BOOL applyInTool(NSString *path) {
    if (!path)
        return NO;
    NSURL *tool = [[NSBundle mainBundle].bundleURL URLByAppendingPathComponent:@"../../../MacOS/mousecloak"].URLByStandardizingPath;
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = tool;
    task.arguments = @[ @"--suppressCopyright", @"--apply", path ];
    task.standardOutput = [NSFileHandle fileHandleWithNullDevice];
    if (![task launchAndReturnError:NULL])
        return applyCapeAtPath(path);
    [task waitUntilExit];
    // The tool always exits with 0, so look at what it recorded
    MCSynchronizePreferences();
    return [path.lastPathComponent.stringByDeletingPathExtension isEqualToString:MCDefault(MCPreferencesAppliedCursorKey)];
}

@implementation HelperController

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    NSDistributedNotificationCenter *center = [NSDistributedNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(settingsChanged:) name:MCSettingsChangedNotification object:nil
     suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [center addObserver:self selector:@selector(appearanceChanged:) name:@"AppleInterfaceThemeChangedNotification" object:nil
     suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];

    MCCapeApplier = applyInTool;
    MCSynchronizePreferences();
    [self chooseCapeForAppearance];
    startListening();
    [[FramePlayer sharedPlayer] start];
    [self updateFromSettings];
}

- (void)settingsChanged:(NSNotification *)notification {
    MCSynchronizePreferences();
    [self updateFromSettings];
}

- (void)updateFromSettings {
    BOOL showsItem = MCFlag(MCPreferencesMenuBarKey);
    if (showsItem && !self.statusItem) {
        self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];
        self.statusItem.button.image = [NSImage imageWithSystemSymbolName:@"cursorarrow.rays" accessibilityDescription:@"Mousecape"];
        NSMenu *menu = [[NSMenu alloc] init];
        menu.delegate = self;
        self.statusItem.menu = menu;
    } else if (!showsItem && self.statusItem) {
        [[NSStatusBar systemStatusBar] removeStatusItem:self.statusItem];
        self.statusItem = nil;
    }

    [self.guardTimer invalidate];
    self.guardTimer = nil;
    self.expectedArrow = [self currentArrow];
    if (MCFlag(MCPreferencesGuardKey)) {
        self.guardTimer = [NSTimer scheduledTimerWithTimeInterval:MCGuardInterval target:self selector:@selector(checkCursors) userInfo:nil repeats:YES];
        self.guardTimer.tolerance = 1;
    }
}

#pragma mark - Capes

- (NSString *)libraryPath {
    return [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"Mousecape/capes"];
}

- (void)applyCapeWithIdentifier:(NSString *)identifier {
    NSString *path = [[self.libraryPath stringByAppendingPathComponent:identifier] stringByAppendingPathExtension:@"cape"];
    if (applyInTool(path))
        [self appliedCapeChanged];
}

- (void)appliedCapeChanged {
    self.expectedArrow = [self currentArrow];
    MCSynchronizePreferences();
    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:MCAppliedCapeChangedNotification object:nil userInfo:nil deliverImmediately:YES];
}

#pragma mark - Appearance

+ (NSString *)capeIdentifierForDarkMode:(BOOL)dark light:(NSString *)light dark:(NSString *)darkCape {
    NSString *first = dark ? darkCape : light, *second = dark ? light : darkCape;
    return first.length ? first : (second.length ? second : nil);
}

/// Applies the cape for the current appearance if a different one is in use.
- (void)chooseCapeForAppearance {
    if (!MCFlag(MCPreferencesFollowAppearanceKey))
        return;
    BOOL dark = [[[NSUserDefaults standardUserDefaults] stringForKey:@"AppleInterfaceStyle"] isEqualToString:@"Dark"];
    NSString *identifier = [HelperController capeIdentifierForDarkMode:dark light:MCDefault(MCPreferencesLightCapeKey) dark:MCDefault(MCPreferencesDarkCapeKey)];
    if (identifier && ![identifier isEqualToString:MCDefault(MCPreferencesAppliedCursorKey)])
        [self applyCapeWithIdentifier:identifier];
}

- (void)appearanceChanged:(NSNotification *)notification {
    // The new style is written slightly after the notification
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        MCSynchronizePreferences();
        [self chooseCapeForAppearance];
    });
}

#pragma mark - Guard

- (NSArray *)currentArrow {
    NSDictionary *arrow = capeWithIdentifier(@"com.apple.coregraphics.ArrowS") ?: capeWithIdentifier(@"com.apple.coregraphics.Arrow");
    if (!arrow)
        return nil;
    // The frame count and the last digits of the hot spot change while FramePlayer is playing
    return @[ arrow[MCCursorDictionaryPointsWideKey], arrow[MCCursorDictionaryPointsHighKey],
              @(round([arrow[MCCursorDictionaryHotSpotXKey] doubleValue] * 4)), @(round([arrow[MCCursorDictionaryHotSpotYKey] doubleValue] * 4)) ];
}

- (void)checkCursors {
    MCSynchronizePreferences();
    NSString *applied = MCDefault(MCPreferencesAppliedCursorKey);
    NSArray *arrow = [self currentArrow];
    if (!applied || !arrow || [arrow isEqualToArray:self.expectedArrow])
        return;
    [self applyCapeWithIdentifier:applied];
}

#pragma mark - Menu

/// The names and identifiers the app has written down, without capes that have been deleted since.
- (NSArray<NSDictionary *> *)capes {
    NSString *index = [self.libraryPath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"Index.plist"];
    NSMutableArray *capes = [NSMutableArray array];
    for (NSDictionary *cape in [NSArray arrayWithContentsOfFile:index]) {
        NSString *path = [[self.libraryPath stringByAppendingPathComponent:cape[@"identifier"]] stringByAppendingPathExtension:@"cape"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:path])
            [capes addObject:cape];
    }
    return capes;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    MCSynchronizePreferences();
    NSString *applied = MCDefault(MCPreferencesAppliedCursorKey);
    [menu removeAllItems];

    [menu addItem:[NSMenuItem sectionHeaderWithTitle:@"Capes"]];
    for (NSDictionary *cape in self.capes) {
        NSMenuItem *item = [menu addItemWithTitle:cape[@"name"] action:@selector(chooseCape:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = cape[@"identifier"];
        item.image = cape[@"icon"] ? [[NSImage alloc] initWithData:cape[@"icon"]] : nil;
        item.image.size = NSMakeSize(18, 18);
        item.state = [cape[@"identifier"] isEqualToString:applied] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *restore = [menu addItemWithTitle:@"Restore macOS Cursors" action:@selector(restoreCursors) keyEquivalent:@""];
    restore.target = self;
    // Without an action the item is shown as unavailable
    if (!applied)
        restore.action = NULL;
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItemWithTitle:@"Open Mousecape" action:@selector(openApp) keyEquivalent:@""].target = self;
}

- (void)chooseCape:(NSMenuItem *)item {
    // A choice made by hand becomes the one for the current appearance
    if (MCFlag(MCPreferencesFollowAppearanceKey)) {
        BOOL dark = [[[NSUserDefaults standardUserDefaults] stringForKey:@"AppleInterfaceStyle"] isEqualToString:@"Dark"];
        MCSetDefaultFor(item.representedObject, dark ? MCPreferencesDarkCapeKey : MCPreferencesLightCapeKey,
                        (__bridge NSString *)kCFPreferencesCurrentUser, (__bridge NSString *)kCFPreferencesAnyHost);
    }
    [self applyCapeWithIdentifier:item.representedObject];
}

- (void)restoreCursors {
    resetAllCursors();
    [self appliedCapeChanged];
}

- (void)openApp {
    // Mousecape.app/Contents/Library/LoginItems/helper.app
    NSURL *app = [NSBundle mainBundle].bundleURL;
    for (int i = 0; i < 4; i++)
        app = app.URLByDeletingLastPathComponent;
    [[NSWorkspace sharedWorkspace] openApplicationAtURL:app configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
}

@end
