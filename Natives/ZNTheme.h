#import <UIKit/UIKit.h>

// ZENITH NEXUS look: black and charcoal surfaces with a violet accent
@interface ZNTheme : NSObject
+ (UIColor *)background;
+ (UIColor *)card;
+ (UIColor *)accent;
+ (void)applyToWindow:(UIWindow *)window;
@end

// Subtle top-to-bottom gradient for screen backgrounds
@interface ZNGradientView : UIView
@end
