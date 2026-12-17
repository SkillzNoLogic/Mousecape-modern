//
//  listen.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_listen_h
#define Mousecape_listen_h

extern NSString *appliedCapePathForUser(NSString *user);
/// How `startListening` and its callbacks apply a cape. `applyCapeAtPath` unless replaced.
extern BOOL (*MCCapeApplier)(NSString *path);
/// Applies the current cape and keeps it applied across display and user changes. Returns immediately.
extern void startListening(void);
/// Does the same and runs until the process ends.
extern void listener(void);

#endif
