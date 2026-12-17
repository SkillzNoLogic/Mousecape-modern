//
//  Keeps the cape applied in the background, follows Light and Dark Mode, and shows the menu bar item.
//

#import <Cocoa/Cocoa.h>

@interface HelperController : NSObject <NSApplicationDelegate, NSMenuDelegate>
/// Identifier of the cape chosen for an appearance, falling back to the other one if only one is set.
+ (NSString *)capeIdentifierForDarkMode:(BOOL)dark light:(NSString *)light dark:(NSString *)darkCape;
@end
