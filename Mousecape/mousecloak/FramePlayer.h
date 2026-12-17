//
//  Plays animations with more frames than macOS accepts.
//
//  The window server refuses cursors with more than 24 frames, so applying a cape registers an evenly sampled
//  version of longer ones. While this runs, it replaces that with the full animation by registering each frame
//  when it is due, but only for the cursor that is on screen.
//

#import <Foundation/Foundation.h>

@interface FramePlayer : NSObject
+ (instancetype)sharedPlayer;

/// Starts following the applied cape. The app and its helper can both do this; only one plays at a time.
- (void)start;
/// Goes back to the sampled animation, which macOS plays by itself. Call before the process ends.
- (void)stop;

@property (readonly, getter=isPlaying) BOOL playing;
@end
