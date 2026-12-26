import UIKit

@objc(LGBubbleExtractedInfo)
public final class LGBubbleExtractedInfo: NSObject {
    @objc public var messageId: Int32 = 0
    @objc public var peerKey: String = "tg"
    @objc public var text: String = ""
    @objc public var timestamp: Int32 = 0
    @objc public var isEditedInTelegram: Bool = false
    @objc public var isStreamingPending: Bool = false
}

@objc(LGSwiftBridge)
public final class LGSwiftBridge: NSObject {

    /// Unwraps Swift Optional `Any` via Mirror if needed.
    private static func unwrapOptional(_ value: Any) -> Any? {
        let m = Mirror(reflecting: value)
        if m.displayStyle != .optional {
            return value
        }
        return m.children.first?.value
    }

    /// Searches a Mirror hierarchy (including superclass mirrors) for a named child property.
    private static func findChild(named target: String, in object: Any) -> Any? {
        var current: Mirror? = Mirror(reflecting: object)
        while let mirror = current {
            for child in mirror.children {
                if child.label == target {
                    return unwrapOptional(child.value)
                }
            }
            current = mirror.superclassMirror
        }
        return nil
    }

    /// Extracts `CALayer` safely via KVC (works for both layer-backed and view-backed ASDisplayNodes).
    private static func layerFromASNode(_ nodeObj: AnyObject) -> CALayer? {
        let layerSel = NSSelectorFromString("layer")
        guard nodeObj.responds(to: layerSel) else { return nil }
        return nodeObj.value(forKey: "layer") as? CALayer
    }

    /// Extracts `(peerKey, messageId)` from Postbox `MessageId` (`peerId: PeerId, namespace: Int32, id: Int32`).
    private static func parsePostboxMessageId(_ idObj: Any) -> (peerKey: String, msgId: Int32)? {
        var foundId: Int32?
        var foundNamespace: Int32?
        var foundPeerDesc: String = "peer"

        let m = Mirror(reflecting: idObj)
        for child in m.children {
            if child.label == "id", let v = child.value as? Int32 {
                foundId = v
            } else if child.label == "namespace", let ns = child.value as? Int32 {
                foundNamespace = ns
            } else if child.label == "peerId" {
                foundPeerDesc = String(describing: child.value)
            }
        }

        if let mid = foundId, mid > 0, (foundNamespace == nil || foundNamespace == 0) {
            return (foundPeerDesc, mid)
        }
        return nil
    }

    /// Recursively walks `ChatMessageItemContent` (`.message` or `.group`) to find `Postbox.Message`.
    private static func locatePostboxMessage(in value: Any, depth: Int = 0) -> LGBubbleExtractedInfo? {
        if depth > 6 { return nil }
        guard let unwrapped = unwrapOptional(value) else { return nil }

        let mirror = Mirror(reflecting: unwrapped)

        var idCandidate: Any?
        var textCandidate: String?
        var tsCandidate: Int32 = 0
        var attributesCandidate: Any?

        for child in mirror.children {
            switch child.label {
            case "id":
                idCandidate = child.value
            case "text":
                textCandidate = child.value as? String
            case "timestamp":
                if let ts = child.value as? Int32 { tsCandidate = ts }
            case "attributes":
                attributesCandidate = child.value
            default:
                break
            }
        }

        if let idObj = idCandidate,
           let textVal = textCandidate,
           let parsed = parsePostboxMessageId(idObj) {
            let info = LGBubbleExtractedInfo()
            info.messageId = parsed.msgId
            info.peerKey = parsed.peerKey
            info.text = textVal
            info.timestamp = tsCandidate
            if let attrs = attributesCandidate {
                let attrsDesc = String(describing: attrs)
                if attrsDesc.contains("EditedMessageAttribute") {
                    info.isEditedInTelegram = true
                }
                if attrsDesc.contains("PendingProcessingMessageAttribute") ||
                   attrsDesc.contains("UpdatingMedia") {
                    info.isStreamingPending = true
                }
            }
            return info
        }

        for child in mirror.children {
            if let hit = locatePostboxMessage(in: child.value, depth: depth + 1) {
                return hit
            }
        }
        return nil
    }

    @objc(extractMessageInfoFromNode:)
    public static func extractMessageInfo(fromNode node: AnyObject) -> LGBubbleExtractedInfo? {
        if let item = findChild(named: "item", in: node) {
            if let content = findChild(named: "content", in: item),
               let info = locatePostboxMessage(in: content) {
                return info
            }
            if let msg = findChild(named: "message", in: item),
               let info = locatePostboxMessage(in: msg) {
                return info
            }
        }
        return nil
    }

    @objc(detectBubbleDirectionFromBackgroundNode:)
    public static func detectBubbleDirection(fromBackgroundNode bgNode: AnyObject?) -> Int {
        guard let bgNode = bgNode else { return -1 }
        if let typeVal = findChild(named: "type", in: bgNode) {
            let desc = String(describing: typeVal)
            if desc.contains("outgoing") {
                return 1
            } else if desc.contains("incoming") {
                return 0
            }
        }
        return -1
    }

    @objc(extractBubbleMaskFromBackgroundNode:)
    public static func extractBubbleMask(fromBackgroundNode bgNode: AnyObject?) -> Int {
        guard let bgNode = bgNode, let typeVal = findChild(named: "type", in: bgNode) else {
            return -1
        }
        let desc = String(describing: typeVal)
        let isOutgoing: Bool
        if desc.contains("outgoing") {
            isOutgoing = true
        } else if desc.contains("incoming") {
            isOutgoing = false
        } else if desc == "none" || desc.hasSuffix(".none") {
            return -2
        } else {
            return -1
        }
        let mergedTop = desc.contains("Top") || desc.contains("Both")
        let mergedBottom = desc.contains("Bottom") || desc.contains("Both")
        var mask = isOutgoing ? 1 : 0
        if mergedTop { mask |= 2 }
        if mergedBottom { mask |= 4 }
        return mask
    }

    // MARK: - Bubble Subnode Accessors

    @objc(extractBackgroundNodeFromBubbleNode:)
    public static func extractBackgroundNode(fromBubbleNode bubbleNode: AnyObject?) -> AnyObject? {
        guard let bubbleNode = bubbleNode else { return nil }
        if let bg = findChild(named: "backgroundNode", in: bubbleNode) {
            return bg as AnyObject
        }
        return nil
    }

    @objc(extractBackdropNodeFromBubbleNode:)
    public static func extractBackdropNode(fromBubbleNode bubbleNode: AnyObject?) -> AnyObject? {
        guard let bubbleNode = bubbleNode else { return nil }
        if let bd = findChild(named: "backgroundWallpaperNode", in: bubbleNode) {
            return bd as AnyObject
        }
        if let bd = findChild(named: "backdropNode", in: bubbleNode) {
            return bd as AnyObject
        }
        return nil
    }

    @objc(extractShadowLayerFromBubbleNode:)
    public static func extractShadowLayer(fromBubbleNode bubbleNode: AnyObject?) -> CALayer? {
        guard let bubbleNode = bubbleNode,
              let shadowObj = findChild(named: "shadowNode", in: bubbleNode) else {
            return nil
        }
        return layerFromASNode(shadowObj as AnyObject)
    }

    // MARK: - Telegram Settings "Мой профиль" Anchor Finder (Settings v1 & Settings v2)

    @objc(findMyProfileAnchorInSettingsNodeOrView:)
    public static func findMyProfileAnchor(inSettingsNodeOrView target: AnyObject?) -> AnyObject? {
        guard let target = target else { return nil }
        let clsName = String(describing: type(of: target))

        // Path A: Settings v1 — PeerInfoScreenNode (ASDisplayNode)
        if clsName.contains("PeerInfoScreenNode") {
            guard let isSettings = findChild(named: "isSettings", in: target) as? Bool, isSettings else {
                return nil
            }
            if let state = findChild(named: "state", in: target),
               let isEditing = findChild(named: "isEditing", in: state) as? Bool,
               isEditing {
                return nil
            }
            guard let regularSections = findChild(named: "regularSections", in: target) else {
                return nil
            }
            let dictMirror = Mirror(reflecting: regularSections)
            for entry in dictMirror.children {
                let pairMirror = Mirror(reflecting: entry.value)
                var keyDesc = ""
                var valObj: AnyObject?
                for pairChild in pairMirror.children {
                    if pairChild.label == "key" || pairChild.label == ".0" {
                        keyDesc = String(describing: pairChild.value)
                    } else if pairChild.label == "value" || pairChild.label == ".1" {
                        valObj = pairChild.value as AnyObject
                    }
                }
                if keyDesc.contains("myProfile"), let sectionNode = valObj {
                    return sectionNode
                }
            }
            return nil
        }

        // Path B: Settings v2 — ProfileSectionStackView (UIView)
        if clsName.contains("ProfileSectionStackView") {
            guard let sectionViews = findChild(named: "sectionViews", in: target) else {
                return nil
            }
            let dictMirror = Mirror(reflecting: sectionViews)
            for entry in dictMirror.children {
                let pairMirror = Mirror(reflecting: entry.value)
                var keyStr = ""
                var sectionViewsBox: Any?
                for pairChild in pairMirror.children {
                    if pairChild.label == "key" || pairChild.label == ".0" {
                        keyStr = (pairChild.value as? String) ?? String(describing: pairChild.value)
                    } else if pairChild.label == "value" || pairChild.label == ".1" {
                        sectionViewsBox = pairChild.value
                    }
                }
                guard let box = sectionViewsBox,
                      let cardView = findChild(named: "card", in: box) as? UIView else {
                    continue
                }
                // Check if section id is "settings.3" (SettingsSection.myProfile) or contains row.id == "myProfile"
                if let rowsVal = findChild(named: "rows", in: cardView) {
                    let rowsMirror = Mirror(reflecting: rowsVal)
                    for rowChild in rowsMirror.children {
                        if let rowId = findChild(named: "id", in: rowChild.value) as? String,
                           rowId == "myProfile" {
                            return cardView
                        }
                    }
                } else if keyStr == "settings.3" {
                    return cardView
                }
            }
            return nil
        }

        return nil
    }

    // MARK: - ChatListItemNode Grouping & Layer Styling Helpers

    @objc(extractChatListRowMaskFromItemNode:)
    public static func extractChatListRowMask(fromItemNode chatListItemNode: AnyObject?) -> Int {
        guard let node = chatListItemNode else { return -1 }

        var isFirst = false
        var isLast = false
        var nextIsPinned = false
        var isPinned = false

        if let lp = findChild(named: "layoutParams", in: node) {
            let lpMirror = Mirror(reflecting: lp)
            for child in lpMirror.children {
                switch child.label {
                case "first", ".1":
                    if let b = child.value as? Bool, b { isFirst = true }
                case "last", ".2":
                    if let b = child.value as? Bool, b { isLast = true }
                case "firstWithHeader", ".3":
                    if let b = child.value as? Bool, b { isFirst = true }
                case "nextIsPinned", ".4":
                    if let b = child.value as? Bool { nextIsPinned = b }
                default:
                    break
                }
            }
        }

        if let item = findChild(named: "item", in: node),
           let indexVal = findChild(named: "index", in: item) {
            let idxDesc = String(describing: indexVal)
            if idxDesc.contains("pinningIndex: Optional(") ||
               (idxDesc.contains("pinningIndex:") && !idxDesc.contains("pinningIndex: nil")) {
                isPinned = true
            }
        }

        var mask = 0
        if isFirst { mask |= 1 }
        if isLast { mask |= 2 }
        if isPinned { mask |= 4 }
        if nextIsPinned { mask |= 8 }
        return mask
    }

    @objc(setChatListItemNativeChromeHidden:forItemNode:)
    public static func setChatListItemNativeChromeHidden(_ hidden: Bool, forItemNode chatListItemNode: AnyObject?) {
        setGenericListItemNativeChromeHidden(hidden, forNode: chatListItemNode)
    }

    @objc(setGenericListItemNativeChromeHidden:forNode:)
    public static func setGenericListItemNativeChromeHidden(_ hidden: Bool, forNode itemNode: AnyObject?) {
        guard let node = itemNode else { return }
        let targetOpacity: Float = hidden ? 0.0 : 1.0
        let chromeFieldNames = [
            "backgroundNode",
            "topStripeNode",
            "bottomStripeNode",
            "separatorNode",
            "maskNode"
        ]
        for field in chromeFieldNames {
            if let subNode = findChild(named: field, in: node),
               let subLayer = layerFromASNode(subNode as AnyObject) {
                subLayer.opacity = targetOpacity
            }
        }
        // ProfileInfoCardView (Settings v2) uses `fill: SimpleLayer`
        if let fillObj = findChild(named: "fill", in: node) {
            if let fillLayer = fillObj as? CALayer {
                fillLayer.opacity = targetOpacity
            } else if let fillView = fillObj as? UIView {
                fillView.layer.opacity = targetOpacity
            }
        }
    }

    @objc(setItemListControllerOverlaysHidden:forView:)
    public static func setItemListControllerOverlaysHidden(_ hidden: Bool, forView controllerView: UIView?) {
        guard let view = controllerView else { return }
        let targetOpacity: Float = hidden ? 0.0 : 1.0

        if let controller = findChild(named: "controller", in: view) {
            let candidateNodeFields = ["_displayNode", "controllerNode", "itemListControllerNode"]
            for nf in candidateNodeFields {
                if let cNode = findChild(named: nf, in: controller) {
                    for overlayName in ["leftOverlayNode", "rightOverlayNode"] {
                        if let ov = findChild(named: overlayName, in: cNode),
                           let ovLayer = layerFromASNode(ov as AnyObject) {
                            ovLayer.opacity = targetOpacity
                        }
                    }
                    if hidden,
                       let listContainer = findChild(named: "listNodeContainer", in: cNode),
                       let lcLayer = layerFromASNode(listContainer as AnyObject) {
                        lcLayer.backgroundColor = UIColor.clear.cgColor
                    }
                }
            }
        }
    }

    // MARK: - GlassBackgroundView & LiquidLensView Chrome Extractors

    @objc(extractNativeEffectViewFromGlassBackground:)
    public static func extractNativeEffectView(fromGlassBackground glassBgView: AnyObject?) -> UIVisualEffectView? {
        guard let obj = glassBgView else { return nil }
        if let nv = findChild(named: "nativeView", in: obj) as? UIVisualEffectView {
            return nv
        }
        if let uiView = obj as? UIView {
            for sub in uiView.subviews {
                if let vev = sub as? UIVisualEffectView {
                    return vev
                }
                for nested in sub.subviews {
                    if let vev = nested as? UIVisualEffectView {
                        return vev
                    }
                }
            }
        }
        return nil
    }

    @objc(isGlassBackgroundVisible:)
    public static func isGlassBackgroundVisible(_ glassBgView: AnyObject?) -> Bool {
        guard let obj = glassBgView else { return false }
        if let params = findChild(named: "params", in: obj),
           let vis = findChild(named: "isVisible", in: params) as? Bool {
            return vis
        }
        return true
    }

    @objc(extractRestingPillFromLiquidLensView:)
    public static func extractRestingPill(fromLiquidLensView lensView: AnyObject?) -> UIView? {
        guard let obj = lensView else { return nil }
        if let pill = findChild(named: "restingBackgroundView", in: obj) as? UIView {
            return pill
        }
        return nil
    }
}
