#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LGBubbleExtractedInfo : NSObject
@property (nonatomic, assign) int32_t messageId;
@property (nonatomic, copy) NSString *peerKey;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) int32_t timestamp;
@property (nonatomic, assign) BOOL isEditedInTelegram;
@property (nonatomic, assign) BOOL isStreamingPending;
@end

@interface LGSwiftBridge : NSObject

/**
 * Extracts Postbox.Message info (messageId, peerKey, text, streaming state) from ChatMessageBubbleItemNode.
 */
+ (nullable LGBubbleExtractedInfo *)extractMessageInfoFromNode:(id)node;

/**
 * Inspects ChatMessageBackground.type via Swift Mirror:
 * returns 1 for outgoing, 0 for incoming, -1 if unknown.
 */
+ (NSInteger)detectBubbleDirectionFromBackgroundNode:(nullable id)bgNode;

/**
 * Inspects ChatMessageBackground.type (incoming/outgoing + Top/Bottom/Both merge type):
 * returns:
 *   -2 if explicitly .none (unbubbled media/sticker — should NOT draw bubble glass!)
 *   -1 if unknown
 *   >= 0 bitmask:
 *     bit 0 (1) = isOutgoing
 *     bit 1 (2) = mergedTop (adjacent grouped bubble above)
 *     bit 2 (4) = mergedBottom (adjacent grouped bubble below)
 */
+ (NSInteger)extractBubbleMaskFromBackgroundNode:(nullable id)bgNode;

/**
 * Direct child node extractors on ChatMessageBubbleItemNode so 100% of message bubbles
 * hide Telegram's opaque gradient backdrop/shadow and sync their glass overlay frame.
 */
+ (nullable id)extractBackgroundNodeFromBubbleNode:(nullable id)bubbleNode;
+ (nullable id)extractBackdropNodeFromBubbleNode:(nullable id)bubbleNode;
+ (nullable CALayer *)extractShadowLayerFromBubbleNode:(nullable id)bubbleNode;

/**
 * Locates the "Мой профиль" ("My Profile") section node or card UIView inside Telegram's Settings screen:
 * supports BOTH Settings v1 (PeerInfoScreenNode.regularSections[.myProfile] when isSettings == true)
 * and Settings v2 (ProfileSectionStackView -> ProfileInfoCardView containing rowId == "myProfile").
 */
+ (nullable id)findMyProfileAnchorInSettingsNodeOrView:(nullable id)target;

/**
 * Extracts ChatListItemNode grouping & pin metadata bitmask:
 *   returns -1 if unavailable, else bitmask:
 *     bit 0 (1) = isFirst
 *     bit 1 (2) = isLast
 *     bit 2 (4) = isPinned
 *     bit 3 (8) = nextIsPinned
 */
+ (NSInteger)extractChatListRowMaskFromItemNode:(nullable id)chatListItemNode;

/**
 * Hides or restores ChatListItemNode's layer-backed flat backgroundNode & separatorNode layers.
 */
+ (void)setChatListItemNativeChromeHidden:(BOOL)hidden forItemNode:(nullable id)chatListItemNode;

/**
 * Hides or restores native backgrounds, stripes, masks, and separators on generic Telegram list/settings nodes
 * (PeerInfoScreenItemSectionContainerNode, ItemList*ItemNode, ContactsPeerItemNode, CallListCallItemNode, ChatMessageDateHeaderNodeImpl).
 */
+ (void)setGenericListItemNativeChromeHidden:(BOOL)hidden forNode:(nullable id)itemNode;

/**
 * Hides or restores ItemListControllerNode's opaque left/right margin overlays so sub-settings screens show
 * seamless edge-to-edge Liquid Glass / Material 3 ambient backdrops.
 */
+ (void)setItemListControllerOverlaysHidden:(BOOL)hidden forView:(nullable UIView *)controllerView;

/**
 * Extracts GlassBackgroundView.nativeView (UIVisualEffectView) and checks GlassBackgroundView.params.isVisible.
 */
+ (nullable UIVisualEffectView *)extractNativeEffectViewFromGlassBackground:(nullable id)glassBgView;
+ (BOOL)isGlassBackgroundVisible:(nullable id)glassBgView;

/**
 * Extracts LiquidLensView.restingBackgroundView (the active selected tab indicator pill in Telegram 13.5's Tab Bar).
 */
+ (nullable UIView *)extractRestingPillFromLiquidLensView:(nullable id)lensView;

@end

NS_ASSUME_NONNULL_END
