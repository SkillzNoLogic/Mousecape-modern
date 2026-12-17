//
//  MCPrefs.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_MCPreferences_h
#define Mousecape_MCPreferences_h

#define kMCDomain @"com.alexzielenski.Mousecape"

extern NSString *MCPreferencesAppliedCursorKey;
/// Whether the applied cape has animations only `FramePlayer` can play in full.
extern NSString *MCPreferencesAppliedIsLongKey;
extern NSString *MCPreferencesAppliedClickActionKey;
extern NSString *MCPreferencesCursorScaleKey;
extern NSString *MCPreferencesDoubleActionKey;
extern NSString *MCPreferencesHandednessKey;
extern NSString *MCPreferencesShadowKey;
/// Missing means yes.
extern NSString *MCPreferencesPlayAllFramesKey;
extern NSString *MCPreferencesMenuBarKey;
/// Reapplies the cape when something puts the system cursors back.
extern NSString *MCPreferencesGuardKey;
extern NSString *MCPreferencesFollowAppearanceKey;
extern NSString *MCPreferencesLightCapeKey;
extern NSString *MCPreferencesDarkCapeKey;

/// Distributed notifications between the app and its helper, which share these preferences.
extern NSString *MCSettingsChangedNotification;
extern NSString *MCAppliedCapeChangedNotification;
/// Writes changes out and picks up those made by other processes.
extern void MCSynchronizePreferences(void);

/// Gives memory that has been freed back to the system shortly. Reading capes leaves tens of megabytes behind.
extern void MCReleaseUnusedMemory(void);

/// A number shared by all of this user's Mousecape processes that changes whenever cursors are applied or restored.
extern int64_t MCCursorGeneration(void);
extern void MCCursorsWillChange(void);
/// Posted with notify(3) each time it changes.
extern const char *MCCursorsChangedNotification;
extern NSString *MCSuppressDeleteLibraryConfirmationKey;
extern NSString *MCSuppressDeleteCursorConfirmationKey;
extern id MCDefaultFor(NSString *key, NSString *user, NSString *host);
extern id MCDefault(NSString *key);
#define MCFlag(key) [MCDefault(key) boolValue]

extern void MCSetDefaultFor(id value, NSString *key, NSString *user, NSString *host);
#define MCSetDefault(value, key) MCSetDefaultFor(value, key, (__bridge NSString *)kCFPreferencesCurrentUser, (__bridge NSString *)kCFPreferencesCurrentHost)
#define MCSetFlag(value, key) MCSetDefault(@(value), key)
#endif