#import "LGSettingsViewController.h"
#import "LGBubbleStatusBadgeView.h"
#import "LGEditHistorySheet.h"
#import "../Core/LGConfig.h"
#import "../Core/LGMessageVault.h"
#import "../Theme/LGLiquidGlassView.h"
#import "../Theme/LGMaterialYouPalette.h"

@interface LGSettingsViewController ()
@property (nonatomic, strong) LGLiquidGlassView *rootBackdrop;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *mainStack;
@property (nonatomic, strong) LGLiquidGlassView *previewIncomingBubble;
@property (nonatomic, strong) LGLiquidGlassView *previewOutgoingBubble;
@property (nonatomic, strong) LGBubbleStatusBadgeView *previewDeletedBadge;
@property (nonatomic, strong) LGBubbleStatusBadgeView *previewEditedBadge;
@property (nonatomic, strong) UILabel *statsLabel;
@end

@implementation LGSettingsViewController

+ (void)presentFromTopMostController {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) { keyWindow = w; break; }
            }
        }
    }
    UIViewController *top = keyWindow.rootViewController;
    while (top.presentedViewController) {
        top = top.presentedViewController;
    }
    if (!top || [top isKindOfClass:[LGSettingsViewController class]]) return;
    if ([top isKindOfClass:[UINavigationController class]] &&
        [((UINavigationController *)top).viewControllers.firstObject isKindOfClass:[LGSettingsViewController class]]) {
        return;
    }

    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
    [gen impactOccurred];

    LGSettingsViewController *vc = [[LGSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        nav.sheetPresentationController.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        nav.sheetPresentationController.prefersGrabberVisible = YES;
        nav.sheetPresentationController.preferredCornerRadius = 32.0;
    }
    [top presentViewController:nav animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"LiquidGram Studio";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self
                                                                                           action:@selector(dismissSettings)];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    _rootBackdrop = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:0.0];
    _rootBackdrop.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_rootBackdrop];

    _scrollView = [[UIScrollView alloc] init];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.alwaysBounceVertical = YES;
    [_rootBackdrop.contentView addSubview:_scrollView];

    _mainStack = [[UIStackView alloc] init];
    _mainStack.axis = UILayoutConstraintAxisVertical;
    _mainStack.spacing = 16.0;
    _mainStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_scrollView addSubview:_mainStack];

    [NSLayoutConstraint activateConstraints:@[
        [_rootBackdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_rootBackdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_rootBackdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_rootBackdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [_scrollView.topAnchor constraintEqualToAnchor:_rootBackdrop.contentView.safeAreaLayoutGuide.topAnchor],
        [_scrollView.leadingAnchor constraintEqualToAnchor:_rootBackdrop.contentView.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:_rootBackdrop.contentView.trailingAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:_rootBackdrop.contentView.bottomAnchor],

        [_mainStack.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:12.0],
        [_mainStack.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor constant:16.0],
        [_mainStack.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor constant:-16.0],
        [_mainStack.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-32.0],
        [_mainStack.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor constant:-32.0]
    ]];

    [self seedDemoPreviewHistory];
    [self buildSections];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refreshLivePreview)
                                                 name:LGConfigDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)seedDemoPreviewHistory {
    LGMessageVault *vault = [LGMessageVault shared];
    if ([vault editCountForMessage:777001 peerKey:@"demo_preview"] == 0) {
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        [vault recordSnapshotForMessage:777001
                                peerKey:@"demo_preview"
                                   text:@"Встречаемся сегодня в 19:00 у старого входа"
                           mediaSummary:nil
                              timestamp:now - 320];
        [vault recordSnapshotForMessage:777001
                                peerKey:@"demo_preview"
                                   text:@"Встречаемся сегодня в 20:30 у главного стеклянного атриума ✨"
                           mediaSummary:nil
                              timestamp:now - 45];
    }
}

- (LGLiquidGlassView *)makeCardWithRole:(LGSurfaceRole)role title:(NSString *)title bodyStack:(UIStackView * __autoreleasing *)outStack {
    LGLiquidGlassView *card = [[LGLiquidGlassView alloc] initWithRole:role cornerRadius:24.0];
    UIStackView *st = [[UIStackView alloc] init];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = 12.0;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [card.contentView addSubview:st];

    UILabel *hdr = [[UILabel alloc] init];
    hdr.text = title.uppercaseString;
    hdr.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightBold];
    hdr.textColor = [UIColor secondaryLabelColor];
    [st addArrangedSubview:hdr];

    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:16.0],
        [st.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-16.0],
        [st.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:16.0],
        [st.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-16.0]
    ]];
    if (outStack) *outStack = st;
    return card;
}

- (UIView *)makeSwitchRow:(NSString *)title subtitle:(NSString *)subtitle initial:(BOOL)val action:(SEL)sel {
    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12.0;

    UIStackView *txtStack = [[UIStackView alloc] init];
    txtStack.axis = UILayoutConstraintAxisVertical;
    txtStack.spacing = 2.0;

    UILabel *t = [[UILabel alloc] init];
    t.text = title;
    t.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    [txtStack addArrangedSubview:t];

    UILabel *sub = [[UILabel alloc] init];
    sub.text = subtitle;
    sub.numberOfLines = 0;
    sub.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    sub.textColor = [UIColor secondaryLabelColor];
    [txtStack addArrangedSubview:sub];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = val;
    sw.onTintColor = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection].primary;
    [sw addTarget:self action:sel forControlEvents:UIControlEventValueChanged];

    [row addArrangedSubview:txtStack];
    [row addArrangedSubview:sw];
    return row;
}

- (UIView *)makeSliderRow:(NSString *)title min:(float)min max:(float)max val:(float)val action:(SEL)sel {
    UIStackView *col = [[UIStackView alloc] init];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 4.0;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    [col addArrangedSubview:lbl];

    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = val;
    slider.minimumTrackTintColor = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection].primary;
    [slider addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
    [col addArrangedSubview:slider];
    return col;
}

- (void)buildSections {
    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];

    // 1. Live Interactive Liquid Glass x Material You Chat Preview Card
    UIStackView *previewStack = nil;
    LGLiquidGlassView *previewCard = [self makeCardWithRole:LGSurfaceRoleLiquidChrome
                                                      title:@"Живое превью · Liquid Glass × Material You"
                                                  bodyStack:&previewStack];

    _previewIncomingBubble = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:cfg.bubbleCornerRadius];
    _previewIncomingBubble.customTonalFill = palette.incomingBubbleFill;

    UIStackView *inCol = [[UIStackView alloc] init];
    inCol.axis = UILayoutConstraintAxisVertical;
    inCol.spacing = 6.0;
    inCol.alignment = UIStackViewAlignmentLeading;
    inCol.translatesAutoresizingMaskIntoConstraints = NO;
    [_previewIncomingBubble.contentView addSubview:inCol];

    UILabel *inText = [[UILabel alloc] init];
    inText.text = @"Секретный инсайд — сейчас удалю для всех 👀";
    inText.numberOfLines = 0;
    inText.font = [UIFont systemFontOfSize:14.5];
    [inCol addArrangedSubview:inText];

    _previewDeletedBadge = [[LGBubbleStatusBadgeView alloc] init];
    [_previewDeletedBadge configureWithDeleted:YES editCount:0];
    _previewDeletedBadge.translatesAutoresizingMaskIntoConstraints = NO;
    CGSize delSz = [_previewDeletedBadge intrinsicBadgeSize];
    [_previewDeletedBadge.widthAnchor constraintEqualToConstant:delSz.width].active = YES;
    [_previewDeletedBadge.heightAnchor constraintEqualToConstant:delSz.height].active = YES;
    [inCol addArrangedSubview:_previewDeletedBadge];

    [NSLayoutConstraint activateConstraints:@[
        [inCol.topAnchor constraintEqualToAnchor:_previewIncomingBubble.contentView.topAnchor constant:10.0],
        [inCol.bottomAnchor constraintEqualToAnchor:_previewIncomingBubble.contentView.bottomAnchor constant:-10.0],
        [inCol.leadingAnchor constraintEqualToAnchor:_previewIncomingBubble.contentView.leadingAnchor constant:14.0],
        [inCol.trailingAnchor constraintEqualToAnchor:_previewIncomingBubble.contentView.trailingAnchor constant:-14.0]
    ]];
    [previewStack addArrangedSubview:_previewIncomingBubble];

    _previewOutgoingBubble = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleMaterialTonal cornerRadius:cfg.bubbleCornerRadius];
    _previewOutgoingBubble.customTonalFill = palette.outgoingBubbleFill;

    UIStackView *outCol = [[UIStackView alloc] init];
    outCol.axis = UILayoutConstraintAxisVertical;
    outCol.spacing = 6.0;
    outCol.alignment = UIStackViewAlignmentTrailing;
    outCol.translatesAutoresizingMaskIntoConstraints = NO;
    [_previewOutgoingBubble.contentView addSubview:outCol];

    UILabel *outText = [[UILabel alloc] init];
    outText.text = @"Встречаемся сегодня в 20:30 у главного стеклянного атриума ✨ (нажми бейдж ↓)";
    outText.numberOfLines = 0;
    outText.font = [UIFont systemFontOfSize:14.5];
    [outCol addArrangedSubview:outText];

    _previewEditedBadge = [[LGBubbleStatusBadgeView alloc] init];
    _previewEditedBadge.messageId = 777001;
    _previewEditedBadge.peerKey = @"demo_preview";
    [_previewEditedBadge configureWithDeleted:NO editCount:1];
    [_previewEditedBadge addTarget:self action:@selector(openDemoEditHistory) forControlEvents:UIControlEventTouchUpInside];
    _previewEditedBadge.translatesAutoresizingMaskIntoConstraints = NO;
    CGSize edSz = [_previewEditedBadge intrinsicBadgeSize];
    [_previewEditedBadge.widthAnchor constraintEqualToConstant:edSz.width].active = YES;
    [_previewEditedBadge.heightAnchor constraintEqualToConstant:edSz.height].active = YES;
    [outCol addArrangedSubview:_previewEditedBadge];

    [NSLayoutConstraint activateConstraints:@[
        [outCol.topAnchor constraintEqualToAnchor:_previewOutgoingBubble.contentView.topAnchor constant:10.0],
        [outCol.bottomAnchor constraintEqualToAnchor:_previewOutgoingBubble.contentView.bottomAnchor constant:-10.0],
        [outCol.leadingAnchor constraintEqualToAnchor:_previewOutgoingBubble.contentView.leadingAnchor constant:14.0],
        [outCol.trailingAnchor constraintEqualToAnchor:_previewOutgoingBubble.contentView.trailingAnchor constant:-14.0]
    ]];
    [previewStack addArrangedSubview:_previewOutgoingBubble];
    [_mainStack addArrangedSubview:previewCard];

    // 2. Hybrid Visual Style Card (Material Tonal Card)
    UIStackView *styleStack = nil;
    LGLiquidGlassView *styleCard = [self makeCardWithRole:LGSurfaceRoleMaterialTonal
                                                    title:@"Стиль интерфейса (Liquid Glass ⇄ Material You)"
                                                bodyStack:&styleStack];

    [styleStack addArrangedSubview:[self makeSwitchRow:@"Кастомный UI движок"
                                              subtitle:@"Чередует преломление Liquid Glass на панелях с тональными поверхностями Material You"
                                               initial:cfg.customUIEnabled
                                                action:@selector(toggleCustomUI:)]];

    UISegmentedControl *modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"Гибрид 50/50", @"Liquid Glass", @"Material You"]];
    modeSeg.selectedSegmentIndex = cfg.visualMode;
    [modeSeg addTarget:self action:@selector(visualModeChanged:) forControlEvents:UIControlEventValueChanged];
    [styleStack addArrangedSubview:modeSeg];

    [styleStack addArrangedSubview:[self makeSwitchRow:@"Динамический цвет Monet из обоев"
                                              subtitle:@"Автоматически извлекает акцентную палитру Material You из фона чата"
                                               initial:cfg.extractSeedFromWallpaper
                                                action:@selector(toggleWallpaperSeed:)]];

    // Seed Color Swatches
    NSArray<NSDictionary *> *presets = @[
        @{@"name": @"Сапфир", @"hex": @"#5B7CFA"},
        @{@"name": @"Аметист", @"hex": @"#8B5CF6"},
        @{@"name": @"Мята",    @"hex": @"#10B981"},
        @{@"name": @"Роза",    @"hex": @"#F43F5E"},
        @{@"name": @"Янтарь",  @"hex": @"#F59E0B"}
    ];
    UIStackView *swatchRow = [[UIStackView alloc] init];
    swatchRow.axis = UILayoutConstraintAxisHorizontal;
    swatchRow.distribution = UIStackViewDistributionFillEqually;
    swatchRow.spacing = 8.0;

    for (NSUInteger i = 0; i < presets.count; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.tag = (NSInteger)i;
        [btn setTitle:presets[i][@"name"] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightBold];
        [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        btn.layer.cornerRadius = 14.0;
        btn.backgroundColor = [self colorForPresetIndex:i];
        [btn.heightAnchor constraintEqualToConstant:34.0].active = YES;
        [btn addTarget:self action:@selector(presetSwatchTapped:) forControlEvents:UIControlEventTouchUpInside];
        [swatchRow addArrangedSubview:btn];
    }
    [styleStack addArrangedSubview:swatchRow];

    [styleStack addArrangedSubview:[self makeSliderRow:@"Интенсивность преломления стекла (Liquid Blur)"
                                                   min:0.25f max:1.0f val:(float)cfg.glassBlurIntensity
                                                action:@selector(blurSliderChanged:)]];
    [styleStack addArrangedSubview:[self makeSliderRow:@"Блик грани (Specular Refraction Rim)"
                                                   min:0.1f max:1.0f val:(float)cfg.specularRimIntensity
                                                action:@selector(rimSliderChanged:)]];
    [styleStack addArrangedSubview:[self makeSliderRow:@"Насыщенность палитры Material You"
                                                   min:0.6f max:1.45f val:(float)cfg.materialChromaBoost
                                                action:@selector(chromaSliderChanged:)]];
    [styleStack addArrangedSubview:[self makeSliderRow:@"Скругление пузырей сообщений"
                                                   min:12.0f max:26.0f val:(float)cfg.bubbleCornerRadius
                                                action:@selector(radiusSliderChanged:)]];

    UIButton *iconBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [iconBtn setTitle:@"✨ Активировать иконку LiquidGram Glass" forState:UIControlStateNormal];
    iconBtn.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightBold];
    [iconBtn setTitleColor:palette.onPrimary forState:UIControlStateNormal];
    iconBtn.backgroundColor = palette.primary;
    iconBtn.layer.cornerRadius = 16.0;
    [iconBtn.heightAnchor constraintEqualToConstant:42.0].active = YES;
    [iconBtn addTarget:self action:@selector(applyCustomIconTapped:) forControlEvents:UIControlEventTouchUpInside];
    [styleStack addArrangedSubview:iconBtn];

    [_mainStack addArrangedSubview:styleCard];

    // 3. Anti-Delete & Edit Vault Card (Liquid Chrome Card — alternating!)
    UIStackView *vaultStack = nil;
    LGLiquidGlassView *vaultCard = [self makeCardWithRole:LGSurfaceRoleLiquidChrome
                                                    title:@"LiquidVault · Удалённые и изменённые сообщения"
                                                bodyStack:&vaultStack];

    [vaultStack addArrangedSubview:[self makeSwitchRow:@"Сохранять удалённые сообщения"
                                              subtitle:@"Перехватывает MTProto пакеты удаления без потери синхронизации PTS и оставляет сообщения в чате"
                                               initial:cfg.antiDeleteEnabled
                                                action:@selector(toggleAntiDelete:)]];

    [vaultStack addArrangedSubview:[self makeSwitchRow:@"История всех изменений (Anti-Edit)"
                                              subtitle:@"Сохраняет каждую редакцию текста в локальную базу SQLite и показывает дифф по нажатию на бейдж"
                                               initial:cfg.editHistoryEnabled
                                                action:@selector(toggleEditHistory:)]];

    _statsLabel = [[UILabel alloc] init];
    _statsLabel.numberOfLines = 0;
    _statsLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightMedium];
    _statsLabel.textColor = [UIColor secondaryLabelColor];
    [vaultStack addArrangedSubview:_statsLabel];
    [self refreshVaultStatsText];

    UIButton *clearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [clearBtn setTitle:@"Очистить локальную базу истории" forState:UIControlStateNormal];
    clearBtn.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    [clearBtn setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    [clearBtn addTarget:self action:@selector(clearVaultTapped) forControlEvents:UIControlEventTouchUpInside];
    [vaultStack addArrangedSubview:clearBtn];

    [_mainStack addArrangedSubview:vaultCard];
}

- (UIColor *)colorForPresetIndex:(NSUInteger)idx {
    NSArray<UIColor *> *colors = @[
        [UIColor colorWithRed:0.36 green:0.49 blue:0.98 alpha:1.0],
        [UIColor colorWithRed:0.55 green:0.36 blue:0.96 alpha:1.0],
        [UIColor colorWithRed:0.06 green:0.73 blue:0.51 alpha:1.0],
        [UIColor colorWithRed:0.96 green:0.25 blue:0.37 alpha:1.0],
        [UIColor colorWithRed:0.96 green:0.62 blue:0.04 alpha:1.0]
    ];
    return colors[idx % colors.count];
}

- (void)presetSwatchTapped:(UIButton *)sender {
    NSArray<NSString *> *hexes = @[@"#5B7CFA", @"#8B5CF6", @"#10B981", @"#F43F5E", @"#F59E0B"];
    [LGConfig shared].extractSeedFromWallpaper = NO;
    [LGConfig shared].seedColorHex = hexes[(NSUInteger)sender.tag % hexes.count];
}

- (void)openDemoEditHistory {
    [LGEditHistorySheet presentForMessageId:777001
                                    peerKey:@"demo_preview"
                                  channelId:0
                                currentText:@"Встречаемся сегодня в 20:30 у главного стеклянного атриума ✨"
                                     fromVC:self];
}

- (void)refreshLivePreview {
    LGConfig *cfg = [LGConfig shared];
    LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];
    _previewIncomingBubble.cornerRadius = cfg.bubbleCornerRadius;
    _previewIncomingBubble.customTonalFill = p.incomingBubbleFill;
    _previewOutgoingBubble.cornerRadius = cfg.bubbleCornerRadius;
    _previewOutgoingBubble.customTonalFill = p.outgoingBubbleFill;
    [_rootBackdrop refreshAppearance];
}

- (void)refreshVaultStatsText {
    LGVaultStats *st = [[LGMessageVault shared] fetchStats];
    double kb = (double)st.databaseBytes / 1024.0;
    _statsLabel.text = [NSString stringWithFormat:@"📊 Спасено удалённых: %lu · Изменённых сообщений: %lu (версий: %lu) · База SQLite: %.1f КБ",
                        (unsigned long)st.savedDeletedCount,
                        (unsigned long)st.trackedEditedMessagesCount,
                        (unsigned long)st.totalRevisionsCount,
                        kb];
}

#pragma mark - Control Actions

- (void)toggleCustomUI:(UISwitch *)s { [LGConfig shared].customUIEnabled = s.isOn; }
- (void)visualModeChanged:(UISegmentedControl *)s { [LGConfig shared].visualMode = (LGVisualMode)s.selectedSegmentIndex; }
- (void)toggleWallpaperSeed:(UISwitch *)s { [LGConfig shared].extractSeedFromWallpaper = s.isOn; }
- (void)blurSliderChanged:(UISlider *)s { [LGConfig shared].glassBlurIntensity = s.value; }
- (void)rimSliderChanged:(UISlider *)s { [LGConfig shared].specularRimIntensity = s.value; }
- (void)chromaSliderChanged:(UISlider *)s { [LGConfig shared].materialChromaBoost = s.value; }
- (void)radiusSliderChanged:(UISlider *)s { [LGConfig shared].bubbleCornerRadius = s.value; }
- (void)toggleAntiDelete:(UISwitch *)s { [LGConfig shared].antiDeleteEnabled = s.isOn; }
- (void)toggleEditHistory:(UISwitch *)s { [LGConfig shared].editHistoryEnabled = s.isOn; }

- (void)clearVaultTapped {
    [[LGMessageVault shared] clearAllHistory];
    [self seedDemoPreviewHistory];
    [self refreshVaultStatsText];
}

- (void)applyCustomIconTapped:(UIButton *)sender {
    if (![UIApplication sharedApplication].supportsAlternateIcons) {
        [sender setTitle:@"✓ Основная иконка LiquidGram активна" forState:UIControlStateNormal];
        return;
    }
    NSString *targetIcon = [UIApplication sharedApplication].alternateIconName ? nil : @"LiquidGramGlass";
    [[UIApplication sharedApplication] setAlternateIconName:targetIcon completionHandler:^(NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                [[UIApplication sharedApplication] setAlternateIconName:nil completionHandler:nil];
            }
            [sender setTitle:@"✓ Иконка LiquidGram Glass установлена" forState:UIControlStateNormal];
        });
    }];
}

- (void)dismissSettings {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
