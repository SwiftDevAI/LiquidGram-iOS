import Foundation

@objc(LGBubbleExtractedInfo)
public final class LGBubbleExtractedInfo: NSObject {
    @objc public var messageId: Int32 = 0
    @objc public var peerKey: String = "tg"
    @objc public var text: String = ""
    @objc public var timestamp: Int32 = 0
    @objc public var isEditedInTelegram: Bool = false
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

        // Only track cloud messages (namespace == 0) with valid positive Int32 id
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

        // Check if `unwrapped` itself is `Postbox.Message` (has `id: MessageId` and `text: String`)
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
            }
            return info
        }

        // Otherwise traverse enum associated values / tuple elements / collection first element
        for child in mirror.children {
            if let hit = locatePostboxMessage(in: child.value, depth: depth + 1) {
                return hit
            }
        }
        return nil
    }

    @objc(extractMessageInfoFromNode:)
    public static func extractMessageInfo(fromNode node: AnyObject) -> LGBubbleExtractedInfo? {
        // Fast path for Telegram-iOS: ChatMessageItemView.item -> ChatMessageItem.content -> Postbox.Message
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
}
