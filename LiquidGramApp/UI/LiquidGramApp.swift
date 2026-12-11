import SwiftUI

public enum MainDockTab: Int, CaseIterable, Identifiable {
    case chats = 0
    case vault = 1
    case studio = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .chats:  return "Чаты"
        case .vault:  return "Спасённые"
        case .studio: return "Studio"
        }
    }

    public var icon: String {
        switch self {
        case .chats:  return "bubble.left.and.bubble.right.fill"
        case .vault:  return "shield.lefthalf.filled.badge.checkmark"
        case .studio: return "sparkles"
        }
    }
}

@main
struct LiquidGramApp: App {
    @StateObject private var tg = TelegramService.shared

    var body: some Scene {
        WindowGroup {
            RootContainerView()
                .onAppear {
                    tg.startIfNeeded()
                }
        }
    }
}

struct RootContainerView: View {
    @ObservedObject private var tg = TelegramService.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var vault = LiquidVaultStore.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var activeTab: MainDockTab = .chats

    var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)

        Group {
            if tg.authStep == .ready {
                ZStack(alignment: .bottom) {
                    Group {
                        switch activeTab {
                        case .chats:
                            ChatListView()
                        case .vault:
                            VaultTimelineView()
                        case .studio:
                            StudioSettingsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    floatingDock(palette: palette)
                }
            } else {
                AuthFlowView()
            }
        }
        .tint(palette.primary)
        .animation(.easeInOut(duration: 0.25), value: tg.authStep == .ready)
    }

    private func floatingDock(palette: MonetPalette) -> some View {
        HStack(spacing: 6) {
            ForEach(MainDockTab.allCases) { tab in
                let isSelected = (activeTab == tab)
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                        activeTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16, weight: .bold))
                        Text(tab.title)
                            .font(.system(size: 13.5, weight: .bold))
                        if tab == .vault && vault.rescuedCount > 0 {
                            Text("\(vault.rescuedCount)")
                                .font(.caption2.bold().monospacedDigit())
                                .foregroundStyle(isSelected ? palette.primary : palette.onPrimary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(isSelected ? palette.onPrimary : palette.primary)
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? palette.onPrimary : .primary)
                    .padding(.horizontal, isSelected ? 16 : 13)
                    .padding(.vertical, 11)
                    .background(
                        Group {
                            if isSelected {
                                Capsule().fill(palette.primary)
                            } else {
                                Capsule().fill(.clear)
                            }
                        }
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .hybridSurface(.liquidChrome, cornerRadius: 30)
        .shadow(color: .black.opacity(0.22), radius: 18, x: 0, y: 8)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}
