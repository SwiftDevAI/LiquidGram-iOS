import SwiftUI
import Combine

public enum LGVisualStyleMode: Int, CaseIterable, Identifiable {
    case hybrid5050 = 0
    case liquidGlass = 1
    case materialYou = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .hybrid5050: return "Гибрид 50/50"
        case .liquidGlass: return "Liquid Glass"
        case .materialYou: return "Material You"
        }
    }
}

public enum MonetSeedPreset: String, CaseIterable, Identifiable {
    case lavender = "Лаванда"
    case sapphire = "Сапфир"
    case amethyst = "Аметист"
    case emerald  = "Мята"
    case rose     = "Роза"
    case amber    = "Янтарь"

    public var id: String { rawValue }

    public var hex: String {
        switch self {
        case .lavender: return "#9B7BFF"
        case .sapphire: return "#5B7CFA"
        case .amethyst: return "#8B5CF6"
        case .emerald:  return "#10B981"
        case .rose:     return "#F43F5E"
        case .amber:    return "#F59E0B"
        }
    }

    public var hue: Double {
        switch self {
        case .lavender: return 0.71
        case .sapphire: return 0.63
        case .amethyst: return 0.74
        case .emerald:  return 0.44
        case .rose:     return 0.97
        case .amber:    return 0.10
        }
    }
}

@MainActor
public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    @Published public var antiDeleteEnabled: Bool {
        didSet { UserDefaults.standard.set(antiDeleteEnabled, forKey: "lg_anti_delete") }
    }
    @Published public var editHistoryEnabled: Bool {
        didSet { UserDefaults.standard.set(editHistoryEnabled, forKey: "lg_edit_history") }
    }
    @Published public var ghostReadMode: Bool {
        didSet { UserDefaults.standard.set(ghostReadMode, forKey: "lg_ghost_read") }
    }
    @Published public var visualMode: LGVisualStyleMode {
        didSet { UserDefaults.standard.set(visualMode.rawValue, forKey: "lg_visual_mode") }
    }
    @Published public var seedPreset: MonetSeedPreset {
        didSet { UserDefaults.standard.set(seedPreset.rawValue, forKey: "lg_seed_preset") }
    }
    @Published public var glassBlurOpacity: Double {
        didSet { UserDefaults.standard.set(glassBlurOpacity, forKey: "lg_glass_blur") }
    }
    @Published public var specularRimStrength: Double {
        didSet { UserDefaults.standard.set(specularRimStrength, forKey: "lg_rim_strength") }
    }
    @Published public var bubbleCornerRadius: Double {
        didSet { UserDefaults.standard.set(bubbleCornerRadius, forKey: "lg_bubble_radius") }
    }

    @Published public var customApiId: String {
        didSet { UserDefaults.standard.set(customApiId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "lg_custom_api_id") }
    }
    @Published public var customApiHash: String {
        didSet { UserDefaults.standard.set(customApiHash.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "lg_custom_api_hash") }
    }

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: [
            "lg_anti_delete": true,
            "lg_edit_history": true,
            "lg_ghost_read": false,
            "lg_visual_mode": LGVisualStyleMode.hybrid5050.rawValue,
            "lg_seed_preset": MonetSeedPreset.lavender.rawValue,
            "lg_glass_blur": 0.84,
            "lg_rim_strength": 0.78,
            "lg_bubble_radius": 21.0
        ])

        self.antiDeleteEnabled = d.bool(forKey: "lg_anti_delete")
        self.editHistoryEnabled = d.bool(forKey: "lg_edit_history")
        self.ghostReadMode = d.bool(forKey: "lg_ghost_read")
        self.visualMode = LGVisualStyleMode(rawValue: d.integer(forKey: "lg_visual_mode")) ?? .hybrid5050
        self.seedPreset = MonetSeedPreset(rawValue: d.string(forKey: "lg_seed_preset") ?? "") ?? .lavender
        self.glassBlurOpacity = d.double(forKey: "lg_glass_blur")
        self.specularRimStrength = d.double(forKey: "lg_rim_strength")
        self.bubbleCornerRadius = d.double(forKey: "lg_bubble_radius")
        self.customApiId = d.string(forKey: "lg_custom_api_id") ?? ""
        self.customApiHash = d.string(forKey: "lg_custom_api_hash") ?? ""
    }

    /// Resolves Telegram API credentials from manual override first, then GitHub Actions Secrets baked into Info.plist.
    public var resolvedApiCredentials: (apiId: Int, apiHash: String)? {
        let manualIdStr = customApiId.trimmingCharacters(in: .whitespacesAndNewlines)
        let manualHash = customApiHash.trimmingCharacters(in: .whitespacesAndNewlines)
        if let mid = Int(manualIdStr), mid > 0, manualHash.count >= 16 {
            return (mid, manualHash)
        }

        let info = Bundle.main.infoDictionary ?? [:]
        let plistIdRaw = (info["TelegramApiId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let plistHash = (info["TelegramApiHash"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let pid = Int(plistIdRaw), pid > 0,
           !plistHash.isEmpty,
           !plistHash.contains("$("),
           plistHash.count >= 16 {
            return (pid, plistHash)
        }
        return nil
    }

    public var hasEmbeddedBuildSecrets: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        let plistIdRaw = (info["TelegramApiId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let plistHash = (info["TelegramApiHash"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (Int(plistIdRaw) ?? 0) > 0 && plistHash.count >= 16 && !plistHash.contains("$(")
    }
}
