#import "ZNTheme.h"

@implementation ZNTheme

+ (UIColor *)background { return [UIColor colorWithRed:0.035 green:0.035 blue:0.047 alpha:1]; }
+ (UIColor *)card { return [UIColor colorWithRed:0.098 green:0.098 blue:0.122 alpha:1]; }
+ (UIColor *)accent { return [UIColor colorWithRed:0.55 green:0.47 blue:1.0 alpha:1]; }

+ (void)applyToWindow:(UIWindow *)window {
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    window.tintColor = self.accent;

    UINavigationBarAppearance *bar = [UINavigationBarAppearance new];
    [bar configureWithOpaqueBackground];
    bar.backgroundColor = self.background;
    bar.shadowColor = UIColor.clearColor;
    bar.titleTextAttributes = @{
        NSForegroundColorAttributeName: UIColor.whiteColor,
        NSFontAttributeName: [UIFont systemFontOfSize:18 weight:UIFontWeightBold]
    };
    UINavigationBar.appearance.standardAppearance = bar;
    UINavigationBar.appearance.scrollEdgeAppearance = bar;

    UITableView.appearance.backgroundColor = self.background;
    UITableView.appearance.separatorColor = [UIColor colorWithWhite:1 alpha:0.07];
    UITableViewCell.appearance.backgroundColor = self.card;
    UISwitch.appearance.onTintColor = self.accent;
    UISegmentedControl.appearance.selectedSegmentTintColor = self.accent;
}

@end

@implementation ZNGradientView

+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        ((CAGradientLayer *)self.layer).colors = @[
            (id)[UIColor colorWithRed:0.11 green:0.09 blue:0.20 alpha:1].CGColor,
            (id)ZNTheme.background.CGColor
        ];
        ((CAGradientLayer *)self.layer).locations = @[@0, @0.45];
    }
    return self;
}

@end
