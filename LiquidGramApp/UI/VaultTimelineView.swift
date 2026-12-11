import SwiftUI

public struct VaultTimelineView: View {
    @ObservedObject private var vault = LiquidVaultStore.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedSegment: Int = 0
    @State private var inspectorTarget: MessageInspectorTarget?

    public init() {}

    public var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)
        let deletedItems = vault.allRescuedMessages()
        let editedItems = vault.allEditedMessageItems()

        NavigationStack {
            ZStack {
                AmbientLiquidBackground()

                ScrollView {
                    VStack(spacing: 12) {
                        Picker("Раздел", selection: $selectedSegment) {
                            Text("🗑 Удалённые (\(deletedItems.count))").tag(0)
                            Text("✎ Изменённые (\(editedItems.count))").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .padding(.bottom, 4)

                        if selectedSegment == 0 {
                            if deletedItems.isEmpty {
                                emptyState(
                                    icon: "trash.slash.fill",
                                    title: "Пока нет перехваченных удалений",
                                    subtitle: "Когда собеседник удалит сообщение «для всех», LiquidGram сохранит его в чате и продублирует здесь.",
                                    palette: palette
                                )
                            } else {
                                ForEach(Array(deletedItems.enumerated()), id: \.element.id) { idx, item in
                                    Button {
                                        inspectorTarget = MessageInspectorTarget(
                                            chatId: item.chatId,
                                            messageId: item.messageId,
                                            currentText: item.text
                                        )
                                    } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            HStack {
                                                Text(item.chatTitle)
                                                    .font(.subheadline.bold())
                                                    .foregroundStyle(palette.primary)
                                                Spacer()
                                                Text("🗑 \(formatDate(item.deletedAt))")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(palette.deletedText)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 3)
                                                    .background(Capsule().fill(palette.deletedFill))
                                            }
                                            if let med = item.mediaLabel {
                                                Text(med)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.secondary)
                                            }
                                            if !item.text.isEmpty {
                                                Text(item.text)
                                                    .font(.body)
                                                    .foregroundStyle(.primary)
                                                    .multilineTextAlignment(.leading)
                                            }
                                            Text("Отправитель: \(item.senderName)")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(16)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .hybridSurface(idx.isMultiple(of: 2) ? .liquidChrome : .materialTonal, cornerRadius: 22)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        } else {
                            if editedItems.isEmpty {
                                emptyState(
                                    icon: "pencil.and.outline",
                                    title: "Пока нет изменённых сообщений",
                                    subtitle: "Любые правки сообщений в открытых и новых диалогах автоматически записываются с подсветкой диффа.",
                                    palette: palette
                                )
                            } else {
                                ForEach(Array(editedItems.enumerated()), id: \.offset) { idx, item in
                                    Button {
                                        inspectorTarget = MessageInspectorTarget(
                                            chatId: item.chatId,
                                            messageId: item.messageId,
                                            currentText: item.latestText
                                        )
                                    } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            HStack {
                                                Text("Сообщение #\(item.messageId)")
                                                    .font(.subheadline.bold())
                                                Spacer()
                                                Text("✎ Правок: \(item.edits)")
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(palette.editedText)
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 3.5)
                                                    .background(Capsule().fill(palette.editedFill))
                                            }
                                            Text(item.latestText)
                                                .font(.body)
                                                .foregroundStyle(.primary)
                                                .lineLimit(3)
                                                .multilineTextAlignment(.leading)
                                            Text("Нажмите, чтобы сравнить оригинал и все версии →")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(palette.primary)
                                        }
                                        .padding(16)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .hybridSurface(idx.isMultiple(of: 2) ? .materialTonal : .liquidChrome, cornerRadius: 22)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
                }
            }
            .navigationTitle("LiquidVault")
            .sheet(item: $inspectorTarget) { t in
                EditHistorySheetView(target: t)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func emptyState(icon: String, title: String, subtitle: String, palette: MonetPalette) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 38, weight: .bold))
                .foregroundStyle(palette.primary)
                .frame(width: 78, height: 78)
                .hybridSurface(.liquidChrome, cornerRadius: 26)
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .padding(.vertical, 48)
    }

    private func formatDate(_ ts: TimeInterval) -> String {
        let df = DateFormatter()
        df.dateFormat = "dd.MM HH:mm"
        return df.string(from: Date(timeIntervalSince1970: ts))
    }
}
