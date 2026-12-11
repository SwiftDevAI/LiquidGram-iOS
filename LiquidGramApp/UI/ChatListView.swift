import SwiftUI
import UIKit

public struct ChatListView: View {
    @Binding public var navigationPath: [Int64]

    @ObservedObject private var tg = TelegramService.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var searchQuery: String = ""
    @State private var showArchived: Bool = false

    public init(navigationPath: Binding<[Int64]>) {
        self._navigationPath = navigationPath
    }

    public var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)
        let sourceChats = showArchived ? tg.archivedChats : tg.mainChats
        let filtered = sourceChats.filter {
            searchQuery.trimmingCharacters(in: .whitespaces).isEmpty
                || $0.title.localizedCaseInsensitiveContains(searchQuery)
                || $0.subtitle.localizedCaseInsensitiveContains(searchQuery)
        }

        NavigationStack(path: $navigationPath) {
            ZStack {
                AmbientLiquidBackground()

                ScrollView {
                    LazyVStack(spacing: 10) {
                        // Search & Main/Archive Capsule Bar (Liquid Glass)
                        HStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                                TextField("Поиск чатов и сообщений…", text: $searchQuery)
                                    .textInputAutocapitalization(.never)
                                if !searchQuery.isEmpty {
                                    Button {
                                        searchQuery = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .hybridSurface(.liquidChrome, cornerRadius: 20)

                            if !tg.archivedChats.isEmpty {
                                Button {
                                    withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                                        showArchived.toggle()
                                    }
                                } label: {
                                    Image(systemName: showArchived ? "tray.full.fill" : "archivebox")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(showArchived ? palette.onPrimary : palette.primary)
                                        .frame(width: 42, height: 42)
                                        .background(
                                            Circle().fill(showArchived ? palette.primary : palette.primary.opacity(0.14))
                                        )
                                }
                            }
                        }
                        .padding(.bottom, 4)

                        if filtered.isEmpty {
                            VStack(spacing: 12) {
                                LiquidGlassEmblem(size: 76, palette: palette)
                                    .padding(.top, 36)
                                Text(sourceChats.isEmpty ? "Синхронизация чатов…" : "Ничего не найдено")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, chat in
                                NavigationLink(value: chat.id) {
                                    ChatRowCard(
                                        chat: chat,
                                        avatarPath: chat.avatarFileId.flatMap { tg.downloadedFiles[$0] },
                                        palette: palette,
                                        useTonalRole: !idx.isMultiple(of: 2)
                                    )
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if idx + 6 >= filtered.count && !showArchived {
                                        tg.loadMoreChats()
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 104) // Leave room for floating Liquid Glass dock
                }
            }
            .navigationTitle(showArchived ? "Архив" : "LiquidGram")
            .navigationDestination(for: Int64.self) { chatId in
                let title = (tg.mainChats + tg.archivedChats).first(where: { $0.id == chatId })?.title ?? "Чат"
                ChatDetailView(chatId: chatId, chatTitle: title)
            }
        }
    }
}

private struct ChatRowCard: View {
    let chat: ChatSummaryItem
    let avatarPath: String?
    let palette: MonetPalette
    let useTonalRole: Bool

    var body: some View {
        HStack(spacing: 13) {
            avatarView

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(chat.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if chat.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(palette.primary)
                    }

                    Spacer(minLength: 4)

                    if chat.timestamp > 0 {
                        Text(shortTime(chat.timestamp))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    if chat.lastMessageDeleted {
                        Text("🗑")
                            .font(.caption2)
                    }
                    if chat.lastMessageEdited {
                        Text("✎")
                            .font(.caption2)
                            .foregroundStyle(palette.primary)
                    }

                    Text(chat.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if chat.unreadCount > 0 {
                        Text(chat.unreadCount > 999 ? "999+" : "\(chat.unreadCount)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(palette.onPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(palette.primary))
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .hybridSurface(useTonalRole ? .materialTonal : .liquidChrome, cornerRadius: 22)
    }

    @ViewBuilder
    private var avatarView: some View {
        let shape = chat.isPinned ? AnyShape(WavyScallopShape()) : AnyShape(Circle())
        if let path = avatarPath, let uiImg = UIImage(contentsOfFile: path) {
            Image(uiImage: uiImg)
                .resizable()
                .scaledToFill()
                .frame(width: 50, height: 50)
                .clipShape(shape)
                .overlay(shape.stroke(palette.primary.opacity(0.45), lineWidth: 1.2))
        } else {
            ZStack {
                shape
                    .fill(
                        LinearGradient(
                            colors: [palette.primary.opacity(0.82), palette.tertiaryAccent.opacity(0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text(initials(from: chat.title))
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
        }
    }

    private func initials(from title: String) -> String {
        let parts = title.split(separator: " ").prefix(2)
        let chars = parts.compactMap { $0.first.map(String.init) }.joined()
        return chars.isEmpty ? "LG" : chars.uppercased()
    }

    private func shortTime(_ unix: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(unix))
        let cal = Calendar.current
        let df = DateFormatter()
        df.dateFormat = cal.isDateInToday(date) ? "HH:mm" : "dd.MM"
        return df.string(from: date)
    }
}
