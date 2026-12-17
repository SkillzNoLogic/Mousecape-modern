//
//  apply.h
//  Mousecape
//
//  Created by Alex Zielenski on 2/1/14.
//  Copyright (c) 2014 Alex Zielenski. All rights reserved.
//

#ifndef Mousecape_apply_h
#define Mousecape_apply_h

extern BOOL applyCursorForIdentifier(NSUInteger frameCount, CGFloat frameDuration, CGPoint hotSpot, CGSize size, NSArray *images, NSString *ident, NSUInteger repeatCount);
extern BOOL applyCapeForIdentifier(NSDictionary *cursor, NSString *identifier, BOOL restore);
/// Finished images of a cape's cursor with all of its frames, with the person's settings applied.
extern NSArray *imagesForPlayback(NSDictionary *cape, NSString *identifier, CGPoint *hotSpot, CGSize *size);
/// Registers one cursor of a cape, as `applyCape` would, under its own or another identifier.
extern BOOL applyCursorFromCape(NSDictionary *cape, NSString *key, NSString *identifier);
extern BOOL applyCape(NSDictionary *dictionary);
extern BOOL applyCapeAtPath(NSString *path);

#endif
