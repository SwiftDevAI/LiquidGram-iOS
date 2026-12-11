#import "LGBubbleStatusBadgeView.h"
#import "../Theme/LGLiquidGlassView.h"
#import "../Theme/LGMaterialYouPalette.h"
#import "../Core/LGConfig.h"

@interface LGBubbleStatusBadgeView ()
@property (nonatomic, strong) LGLiquidGlassView *glassBackground;
@property (nonatomic, strong) UILabel *label;
@end

@implementation LGBubbleStatusBadgeView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _peerKey = @"global";
        _glassBackground = [[LGLiquidGlassView alloc] initWithRole:LGSurfaceRoleHybridPill cornerRadius:10.0];
        _glassBackground.userInteractionEnabled = NO;
        [self addSubview:_glassBackground];

        _label = [[UILabel alloc] init];
        _label.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
        _label.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_label];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(updateColors)
                                                     name:LGConfigDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)configureWithDeleted:(BOOL)isDeleted editCount:(NSUInteger)editCount {
    _isDeleted = isDeleted;
    _editCount = editCount;

    if (!isDeleted && editCount == 0) {
        self.hidden = YES;
        return;
    }
    self.hidden = NO;

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (isDeleted) {
        [parts addObject:@"🗑 Удалено"];
    }
    if (editCount > 0) {
        [parts addObject:[NSString stringWithFormat:@"✎ %lu", (unsigned long)editCount]];
    }
    _label.text = [parts componentsJoinedByString:@" · "];
    [self updateColors];
    [self setNeedsLayout];
}

- (void)updateColors {
    LGMaterialYouPalette *p = [LGMaterialYouPalette currentPaletteForTraitCollection:self.traitCollection];
    if (_isDeleted) {
        _glassBackground.customTonalFill = p.deletedBadgeFill;
        _label.textColor = p.deletedBadgeText;
    } else {
        _glassBackground.customTonalFill = p.editedBadgeFill;
        _label.textColor = p.editedBadgeText;
    }
    [_glassBackground refreshAppearance];
}

- (CGSize)intrinsicBadgeSize {
    if (self.hidden || _label.text.length == 0) return CGSizeZero;
    CGSize textSize = [_label sizeThatFits:CGSizeMake(220, 20)];
    return CGSizeMake(ceil(textSize.width) + 14.0, 20.0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _glassBackground.frame = self.bounds;
    _glassBackground.cornerRadius = self.bounds.size.height * 0.5;
    _label.frame = CGRectInset(self.bounds, 6.0, 1.0);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.93, 0.93) : CGAffineTransformIdentity;
    } completion:nil];
}

@end
