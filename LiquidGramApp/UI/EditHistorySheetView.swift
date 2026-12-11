import SwiftUI
import UIKit

public struct MessageInspectorTarget: Identifiable {
    public var id: String { "\(chatId)_\(messageId)" }
    public let chatId: Int64
    public let messageId: Int64
    public let currentText: String
}

public struct EditHistorySheetView: View {
    public let target: MessageInspectorTarget

    @ObservedObject private var vault = LiquidVaultStore.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var copiedIndex: Int?

    public init(target: MessageInspectorTarget) {
        self.target = target
    }

    public var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)
        let deletedInfo = vault.deletedRecord(chatId: target.chatId, messageId: target.messageId)
        let revisions = resolvedRevisions()

        NavigationStack {
            ZStack {
                AmbientLiquidBackground()

                ScrollView {
                    VStack(spacing: 14) {
                        if let del = deletedInfo {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "trash.slash.fill")
                                    .font(.title3)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Сообщение удалено собеседником")
                                        .font(.subheadline.bold())
                                    Text("Перехвачено LiquidGram: \(formatTimestamp(del.deletedAt))")
                                        .font(.caption)
                                        .opacity(0.9)
                                }
                            }
                            .foregroundStyle(palette.deletedText)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(palette.deletedFill)
                            )
                        }

                        ForEach(Array(revisions.enumerated()), id: \.offset) { idx, rev in
                            let prevText = idx > 0 ? revisions[idx - 1].text : nil
                            let role: HybridSurfaceRole = idx.isMultiple(of: 2) ? .materialTonal : .liquidChrome

                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(badgeTitle(index: idx, total: revisions.count))
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(palette.primary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(palette.primary.opacity(0.16)))

                                    Spacer()

                                    Text(formatTimestamp(rev.capturedAt))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                diffTextView(oldText: prevText, newText: rev.text)
                                    .font(.body)

                                Button {
                                    UIPasteboard.general.string = rev.text
                                    copiedIndex = idx
                                } label: {
                                    Label(
                                        copiedIndex == idx ? "Скопировано ✓" : "Скопировать версию",
                                        systemImage: copiedIndex == idx ? "checkmark.circle.fill" : "doc.on.doc"
                                    )
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.primary)
                                }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .hybridSurface(role, cornerRadius: 22)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("История сообщения")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }

    private func resolvedRevisions() -> [MessageRevisionRecord] {
        let stored = vault.revisions(chatId: target.chatId, messageId: target.messageId)
        if !stored.isEmpty { return stored }
        return [
            MessageRevisionRecord(
                chatId: target.chatId,
                messageId: target.messageId,
                revisionIndex: 0,
                text: target.currentText.isEmpty ? "[Медиа сообщение]" : target.currentText,
                mediaSummary: nil,
                capturedAt: Date().timeIntervalSince1970
            )
        ]
    }

    private func badgeTitle(index: Int, total: Int) -> String {
        if index == 0 { return "ОРИГИНАЛ" }
        if index + 1 == total { return "ТЕКУЩАЯ ВЕРСИЯ · #\(index)" }
        return "ПРАВКА #\(index)"
    }

    private func diffTextView(oldText: String?, newText: String) -> Text {
        guard let oldText, !oldText.isEmpty, oldText != newText else {
            return Text(newText)
        }
        let oldWords = oldText.split(whereSeparator: \.isWhitespace).map(String.init)
        let newWords = newText.split(whereSeparator: \.isWhitespace).map(String.init)
        let oldSet = Set(oldWords)
        let newSet = Set(newWords)

        var composed = Text("")
        let removed = oldWords.filter { !newSet.contains($0) }
        if !removed.isEmpty {
            composed = composed + Text(removed.joined(separator: " ") + "  ")
                .strikethrough(true, color: .red)
                .foregroundColor(.red.opacity(0.85))
        }

        for (i, word) in newWords.enumerated() {
            let suffix = (i + 1 < newWords.count) ? " " : ""
            if !oldSet.contains(word) {
                composed = composed + Text(word + suffix)
                    .bold()
                    .foregroundColor(.green)
            } else {
                composed = composed + Text(word + suffix)
            }
        }
        return composed
    }

    private func formatTimestamp(_ ts: TimeInterval) -> String {
        let df = DateFormatter()
        df.dateFormat = "dd MMM · HH:mm:ss"
        return df.string(from: Date(timeIntervalSince1970: ts))
    }
}
