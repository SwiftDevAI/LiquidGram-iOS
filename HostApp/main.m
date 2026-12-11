#import <UIKit/UIKit.h>
#import <objc/message.h>

@interface LGHostViewController : UIViewController
@end

@implementation LGHostViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.14 alpha:1.0];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"LiquidGram Sandbox";
    title.font = [UIFont systemFontOfSize:28.0 weight:UIFontWeightHeavy];
    title.textColor = [UIColor whiteColor];
    title.textAlignment = NSTextAlignmentCenter;

    UILabel *sub = [[UILabel alloc] init];
    Class studioCls = NSClassFromString(@"LGSettingsViewController");
    sub.text = studioCls
        ? @"✓ LiquidGram.dylib успешно инжектирован!\nLiquid Glass × Material You + Anti-Delete активны.\n\nНажмите кнопку ниже или сделайте двойной тап 3 пальцами."
        : @"Ожидание инжекта LiquidGram.dylib...";
    sub.numberOfLines = 0;
    sub.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    sub.textColor = [UIColor colorWithWhite:0.82 alpha:1.0];
    sub.textAlignment = NSTextAlignmentCenter;

    UIButton *openBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [openBtn setTitle:@"Открыть LiquidGram Studio" forState:UIControlStateNormal];
    openBtn.titleLabel.font = [UIFont systemFontOfSize:16.5 weight:UIFontWeightBold];
    [openBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    openBtn.backgroundColor = [UIColor colorWithRed:0.36 green:0.49 blue:0.98 alpha:1.0];
    openBtn.layer.cornerRadius = 22.0;
    [openBtn.heightAnchor constraintEqualToConstant:50.0].active = YES;
    [openBtn addTarget:self action:@selector(openStudio) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title, sub, openBtn]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 20.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28.0],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28.0]
    ]];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self openStudio];
        });
    });
}

- (void)openStudio {
    Class studioCls = NSClassFromString(@"LGSettingsViewController");
    SEL sel = NSSelectorFromString(@"presentFromTopMostController");
    if (studioCls && [studioCls respondsToSelector:sel]) {
        ((void (*)(id, SEL))objc_msgSend)(studioCls, sel);
    }
}

@end

@interface LGHostAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation LGHostAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[LGHostViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

@end

int main(int argc, char * argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([LGHostAppDelegate class]));
    }
}
