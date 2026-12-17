//
//  MCPrefs.m
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#import "MCPrefs.h"
#import <malloc/malloc.h>
#import <notify.h>
#import <stdatomic.h>
#import <sys/mman.h>
#import <fcntl.h>
#import <unistd.h>

NSString *MCPreferencesAppliedCursorKey          = @"MCAppliedCursor";
NSString *MCPreferencesAppliedIsLongKey          = @"MCAppliedIsLong";
NSString *MCPreferencesAppliedClickActionKey     = @"MCLibraryClickAction";
NSString *MCPreferencesCursorScaleKey            = @"MCCursorScale";
NSString *MCPreferencesDoubleActionKey           = @"MCDoubleAction";
NSString *MCPreferencesHandednessKey             = @"MCHandedness";
NSString *MCPreferencesShadowKey                 = @"MCCursorShadow";
NSString *MCPreferencesPlayAllFramesKey          = @"MCPlayAllFrames";
NSString *MCPreferencesMenuBarKey                = @"MCShowMenuBar";
NSString *MCPreferencesGuardKey                  = @"MCGuardCursors";
NSString *MCPreferencesFollowAppearanceKey       = @"MCFollowAppearance";
NSString *MCPreferencesLightCapeKey              = @"MCLightCape";
NSString *MCPreferencesDarkCapeKey               = @"MCDarkCape";
NSString *MCSettingsChangedNotification          = @"com.alexzielenski.mousecape.settingsChanged";
NSString *MCAppliedCapeChangedNotification       = @"com.alexzielenski.mousecape.appliedCapeChanged";

const char *MCCursorsChangedNotification = "com.alexzielenski.mousecape.cursorsChanged";

void MCReleaseUnusedMemory(void) {
    // Later, so that everything autoreleased is gone
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        malloc_zone_pressure_relief(NULL, 0);
    });
}

/// Memory shared through a small file, so checking it costs nothing even many times a second.
static _Atomic int64_t *sharedGeneration(void) {
    static _Atomic int64_t *generation = NULL;
    static _Atomic int64_t fallback = 0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *folder = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"Mousecape"];
        [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
        int file = open([folder stringByAppendingPathComponent:@".generation"].fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
        void *memory = MAP_FAILED;
        if (file >= 0 && ftruncate(file, sizeof(int64_t)) == 0)
            memory = mmap(NULL, sizeof(int64_t), PROT_READ | PROT_WRITE, MAP_SHARED, file, 0);
        if (file >= 0)
            close(file);
        generation = memory == MAP_FAILED ? &fallback : memory;
    });
    return generation;
}

int64_t MCCursorGeneration(void) {
    return atomic_load(sharedGeneration());
}

void MCCursorsWillChange(void) {
    atomic_fetch_add(sharedGeneration(), 1);
    notify_post(MCCursorsChangedNotification);
}

void MCSynchronizePreferences(void) {
    CFPreferencesAppSynchronize((CFStringRef)kMCDomain);
    CFPreferencesSynchronize((CFStringRef)kMCDomain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost);
}

NSString *MCSuppressDeleteLibraryConfirmationKey = @"MCSuppressDeleteLibraryConfirmationKey";
NSString *MCSuppressDeleteCursorConfirmationKey  = @"MCSuppressDeleteCursorConfirmationKey";
id MCDefaultFor(NSString *key, NSString *user, NSString *host) {
    NSString *value = (NSString *)CFPreferencesCopyValue((CFStringRef)key, (CFStringRef)kMCDomain, (CFStringRef)user, (CFStringRef)host);
    return [value autorelease];
}

id MCDefault(NSString *key) {
    return [(id)CFPreferencesCopyAppValue((CFStringRef)key, (CFStringRef)kMCDomain) autorelease];
}

void MCSetDefaultFor(id value, NSString *key, NSString *user, NSString *host) {
    CFPreferencesSetValue((CFStringRef)key, (CFPropertyListRef)value, (CFStringRef)kMCDomain, (CFStringRef)user, (CFStringRef)host);
    //    CFPreferencesSynchronize((CFStringRef)kMCDomain, (CFStringRef)user, (CFStringRef)host);
}

