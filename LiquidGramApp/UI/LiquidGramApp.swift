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
    @State private var chatNavigationPath: [Int64] = []

    private var isDockVisible: Bool {
        !(activeTab == .chats && !chatNavigationPath.isEmpty)
    }

    var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)

        Group {
            if tg.authStep == .ready {
                ZStack(alignment: .bottom) {
                    Group {
                        switch activeTab {
                        case .chats:
                            ChatListView(navigationPath: $chatNavigationPath)
                        case .vault:
                            VaultTimelineView()
                        case .studio:
                            StudioSettingsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if isDockVisible {
                        floatingDock(palette: palette)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: isDockVisible)
            } else {
                AuthFlowView()
            }
        }
        .tint(palette.primary)
        .animation(.easeInOut(duration: 0.25), value: tg.authStep == .ready)
    }

    private func floatingDock(palette: MonetPalette) -> some View {
        HStack(spacing: 4) {
            ForEach(MainDockTab.allCases) { tab in
                let isSelected = (activeTab == tab)
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                        activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 15, weight: .bold))
                        Text(tab.title)
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if tab == .vault && vault.rescuedCount > 0 {
                            Text("\(vault.rescuedCount)")
                                .font(.caption2.bold().monospacedDigit())
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(isSelected ? palette.primary : palette.onPrimary)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(isSelected ? palette.onPrimary : palette.primary)
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? palette.onPrimary : .primary)
                    .padding(.horizontal, isSelected ? 13 : 10)
                    .padding(.vertical, 10.5)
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
        .padding(5.5)
        .hybridSurface(.liquidChrome, cornerRadius: 30)
        .shadow(color: .black.opacity(0.22), radius: 18, x: 0, y: 8)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}
