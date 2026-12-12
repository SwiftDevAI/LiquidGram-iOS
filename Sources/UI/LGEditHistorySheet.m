#import "LGEditHistorySheet.h"
#import "../Core/LGMessageVault.h"
#import "../Core/LGConfig.h"
#import "../Theme/LGLiquidGlassView.h"
#import "../Theme/LGMaterialYouPalette.h"

@interface LGEditHistorySheet ()
@property (nonatomic, assign) int32_t messageId;
@property (nonatomic, copy) NSString *peerKey;
@property (nonatomic, assign) int64_t channelId;
@property (nonatomic, copy, nullable) NSString *fallbackText;
@property (nonatomic, strong) LGLiquidGlassView *backdropGlass;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stackView;
@end

@implementation LGEditHistorySheet

+ (nullable UIViewController *)topMostViewController {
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
    return top;
}

+ (void)presentForMessageId:(int32_t)messageId
                    peerKey:(NSString *)peerKey
                  channelId:(int64_t)channelId
                currentText:(nullable NSString *)currentText
                     fromVC:(nullable UIViewController *)presenter {
    UIViewController *host = presenter ?: [self topMostViewController];
    if (!host) return;

    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [gen impactOccurred];

    LGEditHistorySheet *sheet = [[LGEditHistorySheet alloc] init];
    sheet.messageId = messageId;
    sheet.peerKey = peerKey ?: @"global";
    sheet.channelId = channelId;
    sheet.fallbackText = currentText;
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;

    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *spc = sheet.sheetPresentationController;
        if (spc) {
            spc.detents = @[[UISheetPresentationControllerDetent mediumDetent],
                            [UISheetPresentationControllerDetent largeDetent]];
            spc.prefersGrabberVisible = YES;
            spc.preferredCornerRadius = 30.0;
        }
    }

    [host presentViewController:sheet animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    _backdropGlass = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleLiquidChrome cornerRadius:30.0];
    _backdropGlass.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_backdropGlass];

    _scrollView = [[UIScrollView alloc] init];
    _scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    _scrollView.alwaysBounceVertical = YES;
    [_backdropGlass.contentView addSubview:_scrollView];

    _stackView = [[UIStackView alloc] init];
    _stackView.axis = UILayoutConstraintAxisVertical;
    _stackView.spacing = 12.0;
    _stackView.translatesAutoresizingMaskIntoConstraints = NO;
    [_scrollView addSubview:_stackView];

    [NSLayoutConstraint activateConstraints:@[
        [_backdropGlass.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_backdropGlass.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_backdropGlass.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_backdropGlass.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [_scrollView.topAnchor constraintEqualToAnchor:_backdropGlass.contentView.topAnchor constant:20.0],
        [_scrollView.leadingAnchor constraintEqualToAnchor:_backdropGlass.contentView.leadingAnchor],
        [_scrollView.trailingAnchor constraintEqualToAnchor:_backdropGlass.contentView.trailingAnchor],
        [_scrollView.bottomAnchor constraintEqualToAnchor:_backdropGlass.contentView.bottomAnchor],

        [_stackView.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:8.0],
        [_stackView.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor constant:18.0],
        [_stackView.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor constant:-18.0],
        [_stackView.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-28.0],
        [_stackView.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor constant:-36.0]
    ]];

    [self buildTimelineContent];
}

- (NSAttributedString *)attributedDiffFrom:(nullable NSString *)oldText
                                        to:(NSString *)newText
                                   palette:(LGMaterialYouPalette *)palette {
    UIFont *bodyFont = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
    UIColor *baseText = palette.isDark ? [UIColor colorWithWhite:0.96 alpha:1.0] : [UIColor colorWithWhite:0.10 alpha:1.0];

    if (!oldText || oldText.length == 0 || [oldText isEqualToString:newText]) {
        return [[NSAttributedString alloc] initWithString:newText
                                               attributes:@{NSFontAttributeName: bodyFont,
                                                            NSForegroundColorAttributeName: baseText}];
    }

    NSArray<NSString *> *oldWords = [oldText componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSArray<NSString *> *newWords = [newText componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSSet<NSString *> *oldSet = [NSSet setWithArray:oldWords];
    NSSet<NSString *> *newSet = [NSSet setWithArray:newWords];

    NSMutableAttributedString *result = [[NSMutableAttributedString alloc] init];

    // Show removed words struck through in rose tonal accent
    NSMutableArray<NSString *> *removed = [NSMutableArray array];
    for (NSString *w in oldWords) {
        if (w.length > 0 && ![newSet containsObject:w]) {
            [removed addObject:w];
        }
    }
    if (removed.count > 0) {
        NSString *remStr = [[removed componentsJoinedByString:@" "] stringByAppendingString:@"  "];
        UIColor *remBg = [UIColor colorWithRed:0.88 green:0.24 blue:0.32 alpha:0.22];
        UIColor *remFg = palette.isDark ? [UIColor colorWithRed:1.0 green:0.62 blue:0.68 alpha:1.0]
                                        : [UIColor colorWithRed:0.68 green:0.10 blue:0.18 alpha:1.0];
        [result appendAttributedString:[[NSAttributedString alloc] initWithString:remStr attributes:@{
            NSFontAttributeName: bodyFont,
            NSForegroundColorAttributeName: remFg,
            NSBackgroundColorAttributeName: remBg,
            NSStrikethroughStyleAttributeName: @(NSUnderlineStyleSingle)
        }]];
    }

    // Highlight newly added words in emerald Material You tonal highlight
    for (NSUInteger i = 0; i < newWords.count; i++) {
        NSString *w = newWords[i];
        NSString *piece = (i + 1 < newWords.count) ? [w stringByAppendingString:@" "] : w;
        if (w.length > 0 && ![oldSet containsObject:w]) {
            UIColor *addBg = [UIColor colorWithRed:0.16 green:0.78 blue:0.46 alpha:0.22];
            UIColor *addFg = palette.isDark ? [UIColor colorWithRed:0.58 green:0.98 blue:0.76 alpha:1.0]
                                            : [UIColor colorWithRed:0.06 green:0.48 blue:0.24 alpha:1.0];
            [result appendAttributedString:[[NSAttributedString alloc] initWithString:piece attributes:@{
                NSFontAttributeName: [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium],
                NSForegroundColorAttributeName: addFg,
                NSBackgroundColorAttributeName: addBg
            }]];
        } else {
            [result appendAttributedString:[[NSAttributedString alloc] initWithString:piece attributes:@{
                NSFontAttributeName: bodyFont,
                NSForegroundColorAttributeName: baseText
            }]];
        }
    }

    return result;
}

- (void)buildTimelineContent {
    LGMaterialYouPalette *palette = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];
    LGMessageVault *vault = [LGMessageVault shared];

    // Header Row
    UIStackView *headerRow = [[UIStackView alloc] init];
    headerRow.axis = UILayoutConstraintAxisHorizontal;
    headerRow.alignment = UIStackViewAlignmentCenter;

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = @"LiquidVault · История сообщения";
    titleLabel.font = [UIFont systemFontOfSize:19.0 weight:UIFontWeightBold];
    titleLabel.textColor = palette.isDark ? [UIColor whiteColor] : [UIColor blackColor];
    [headerRow addArrangedSubview:titleLabel];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [closeBtn setTitle:@"Готово" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    [closeBtn setTitleColor:palette.primary forState:UIControlStateNormal];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [headerRow addArrangedSubview:closeBtn];

    [_stackView addArrangedSubview:headerRow];

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"dd MMM yyyy · HH:mm:ss";

    // Deleted status banner (Material You Error/Rose Tonal Container + Liquid Glass rim)
    NSDate *deletedAt = [vault deletedDateForMessage:_messageId channelId:_channelId];
    if (deletedAt || [vault isMessageDeletedAnyScope:_messageId]) {
        LGLiquidGlassView *delCard = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleHybridPill cornerRadius:18.0];
        delCard.customTonalFill = palette.deletedBadgeFill;

        UILabel *delLabel = [[UILabel alloc] init];
        delLabel.numberOfLines = 0;
        delLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        delLabel.textColor = palette.deletedBadgeText;
        NSString *timeStr = deletedAt ? [df stringFromDate:deletedAt] : @"перехвачено в реальном времени";
        delLabel.text = [NSString stringWithFormat:@"🗑 Собеседник удалил это сообщение (%@), но LiquidGram сохранил его в чате.", timeStr];
        delLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [delCard.contentView addSubview:delLabel];

        [NSLayoutConstraint activateConstraints:@[
            [delLabel.topAnchor constraintEqualToAnchor:delCard.contentView.topAnchor constant:12.0],
            [delLabel.bottomAnchor constraintEqualToAnchor:delCard.contentView.bottomAnchor constant:-12.0],
            [delLabel.leadingAnchor constraintEqualToAnchor:delCard.contentView.leadingAnchor constant:14.0],
            [delLabel.trailingAnchor constraintEqualToAnchor:delCard.contentView.trailingAnchor constant:-14.0]
        ]];
        [_stackView addArrangedSubview:delCard];
    }

    // Revision cards (alternating Material You Tonal & Liquid Glass Chrome)
    NSArray<LGMessageRevision *> *revisions = [vault revisionsForMessage:_messageId peerKey:_peerKey];
    if (revisions.count == 0 && _fallbackText.length > 0) {
        LGMessageRevision *synthetic = [[LGMessageRevision alloc] init];
        synthetic.messageId = _messageId;
        synthetic.peerKey = _peerKey;
        synthetic.revisionIndex = 0;
        synthetic.text = _fallbackText;
        synthetic.capturedAt = [[NSDate date] timeIntervalSince1970];
        revisions = @[synthetic];
    }

    NSString *prevText = nil;
    for (NSUInteger idx = 0; idx < revisions.count; idx++) {
        LGMessageRevision *rev = revisions[idx];
        BOOL isOriginal = (idx == 0);
        BOOL isLatest = (idx + 1 == revisions.count);

        LGSurfaceRole cardRole = (idx % 2 == 0) ? LGSurfaceRoleMaterialTonal : LGSurfaceRoleLiquidChrome;
        LGLiquidGlassView *card = [[LGLiquidGlassView alloc] initWithRole:cardRole cornerRadius:20.0];
        if (isOriginal) {
            card.customTonalFill = [palette.secondaryContainer colorWithAlphaComponent:0.78];
        } else if (isLatest) {
            card.customTonalFill = [palette.primaryContainer colorWithAlphaComponent:0.76];
        }

        UIStackView *cardStack = [[UIStackView alloc] init];
        cardStack.axis = UILayoutConstraintAxisVertical;
        cardStack.spacing = 8.0;
        cardStack.translatesAutoresizingMaskIntoConstraints = NO;
        [card.contentView addSubview:cardStack];

        UIStackView *metaRow = [[UIStackView alloc] init];
        metaRow.axis = UILayoutConstraintAxisHorizontal;
        metaRow.alignment = UIStackViewAlignmentCenter;

        UILabel *badge = [[UILabel alloc] init];
        if (isOriginal) {
            badge.text = @"ОРИГИНАЛ";
        } else if (isLatest) {
            badge.text = [NSString stringWithFormat:@"ТЕКУЩАЯ ВЕРСИЯ (ПРАВКА #%lu)", (unsigned long)idx];
        } else {
            badge.text = [NSString stringWithFormat:@"ПРАВКА #%lu", (unsigned long)idx];
        }
        badge.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightBold];
        badge.textColor = palette.primary;
        [metaRow addArrangedSubview:badge];

        UILabel *timeLbl = [[UILabel alloc] init];
        timeLbl.text = [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:rev.capturedAt]];
        timeLbl.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightMedium];
        timeLbl.textColor = [UIColor secondaryLabelColor];
        timeLbl.textAlignment = NSTextAlignmentRight;
        [metaRow addArrangedSubview:timeLbl];
        [cardStack addArrangedSubview:metaRow];

        UILabel *bodyLbl = [[UILabel alloc] init];
        bodyLbl.numberOfLines = 0;
        bodyLbl.attributedText = [self attributedDiffFrom:prevText to:rev.text palette:palette];
        [cardStack addArrangedSubview:bodyLbl];

        UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [copyBtn setTitle:@"Скопировать текст версии" forState:UIControlStateNormal];
        copyBtn.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
        copyBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        [copyBtn setTitleColor:palette.primary forState:UIControlStateNormal];
        copyBtn.tag = (NSInteger)idx;
        [copyBtn addTarget:self action:@selector(copyRevisionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [cardStack addArrangedSubview:copyBtn];

        [NSLayoutConstraint activateConstraints:@[
            [cardStack.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:14.0],
            [cardStack.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-14.0],
            [cardStack.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:16.0],
            [cardStack.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-16.0]
        ]];

        [_stackView addArrangedSubview:card];
        prevText = rev.text;
    }
}

- (void)copyRevisionTapped:(UIButton *)sender {
    NSArray<LGMessageRevision *> *revisions = [[LGMessageVault shared] revisionsForMessage:_messageId peerKey:_peerKey];
    NSString *txt = (sender.tag >= 0 && (NSUInteger)sender.tag < revisions.count)
        ? revisions[(NSUInteger)sender.tag].text
        : _fallbackText;
    if (txt.length > 0) {
        [UIPasteboard generalPasteboard].string = txt;
        [sender setTitle:@"✓ Скопировано в буфер" forState:UIControlStateNormal];
    }
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
