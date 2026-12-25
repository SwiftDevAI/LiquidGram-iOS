#import "LGBubbleStatusBadgeView.h"
#import "../Theme/LGMaterialYouPalette.h"
#import "../Core/LGConfig.h"

@interface LGBubbleStatusBadgeView ()
@property (nonatomic, strong) UIView *m3ChipContainer;
@property (nonatomic, strong) UILabel *label;
@end

@implementation LGBubbleStatusBadgeView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _peerKey = @"global";

        // Genuine Material 3 Expressive Tonal Chip (pill at rest -> morphs to 6pt squircle on press!)
        _m3ChipContainer = [[UIView alloc] init];
        _m3ChipContainer.userInteractionEnabled = NO;
        _m3ChipContainer.layer.cornerCurve = kCACornerCurveContinuous;
        _m3ChipContainer.layer.borderWidth = 1.0;
        [self addSubview:_m3ChipContainer];

        _label = [[UILabel alloc] init];
        _label.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightBold];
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
        _m3ChipContainer.backgroundColor = p.errorContainer;
        _m3ChipContainer.layer.borderColor = [p.error colorWithAlphaComponent:0.32].CGColor;
        _label.textColor = p.onErrorContainer;
    } else {
        _m3ChipContainer.backgroundColor = p.tertiaryContainer;
        _m3ChipContainer.layer.borderColor = [p.tertiary colorWithAlphaComponent:0.32].CGColor;
        _label.textColor = p.onTertiaryContainer;
    }
}

- (CGSize)intrinsicBadgeSize {
    if (self.hidden || _label.text.length == 0) return CGSizeZero;
    CGSize textSize = [_label sizeThatFits:CGSizeMake(220, 22)];
    return CGSizeMake(ceil(textSize.width) + 16.0, 22.0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _m3ChipContainer.frame = self.bounds;
    if (!self.isHighlighted) {
        _m3ChipContainer.layer.cornerRadius = self.bounds.size.height * 0.5;
    }
    _label.frame = CGRectInset(self.bounds, 7.0, 1.0);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    CGFloat restRadius = fmax(11.0, self.bounds.size.height * 0.5);
    CGFloat targetRadius = highlighted ? 6.0 : restRadius;
    // Material 3 Expressive fastSpatial spring corner morph (ContainerShapeRound -> PressedContainerShape)
    [UIView animateWithDuration:0.28
                          delay:0.0
         usingSpringWithDamping:0.68
          initialSpringVelocity:0.9
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        self->_m3ChipContainer.layer.cornerRadius = targetRadius;
        self.transform = highlighted ? CGAffineTransformMakeScale(0.95, 0.95) : CGAffineTransformIdentity;
    } completion:nil];
}

@end
