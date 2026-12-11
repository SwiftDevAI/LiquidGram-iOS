import SwiftUI
import UIKit

public struct ChatDetailView: View {
    public let chatId: Int64
    public let chatTitle: String

    @ObservedObject private var tg = TelegramService.shared
    @ObservedObject private var vault = LiquidVaultStore.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var draftText: String = ""
    @State private var replyTarget: ChatDisplayMessage?
    @State private var inspectorTarget: MessageInspectorTarget?

    public init(chatId: Int64, chatTitle: String) {
        self.chatId = chatId
        self.chatTitle = chatTitle
    }

    public var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)
        let messages = tg.messagesByChat[chatId] ?? []

        ZStack {
            AmbientLiquidBackground()

            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 9) {
                            if !messages.isEmpty {
                                Button {
                                    tg.loadOlderMessages(chatId: chatId)
                                } label: {
                                    Text("Загрузить ранние сообщения")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.primary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .hybridSurface(.liquidChrome, cornerRadius: 16)
                                }
                                .padding(.vertical, 6)
                            }

                            ForEach(messages) { msg in
                                MessageBubbleRow(
                                    msg: msg,
                                    photoPath: msg.photoFileId.flatMap { tg.downloadedFiles[$0] } ?? msg.fallbackPhotoPath,
                                    replyPreview: msg.replyToMessageId.flatMap { rid in
                                        messages.first(where: { $0.id == rid })
                                    },
                                    palette: palette,
                                    cornerRadius: CGFloat(settings.bubbleCornerRadius),
                                    onInspect: {
                                        inspectorTarget = MessageInspectorTarget(
                                            chatId: chatId,
                                            messageId: msg.id,
                                            currentText: msg.text
                                        )
                                    },
                                    onReply: {
                                        replyTarget = msg
                                    }
                                )
                                .id(msg.id)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                    }
                    .onChange(of: messages.last?.id) { _, lastId in
                        if let lastId {
                            withAnimation(.easeOut(duration: 0.22)) {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }

                composerBar(palette: palette)
            }
        }
        .navigationTitle(chatTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            tg.openConversation(chatId: chatId)
        }
        .onDisappear {
            tg.closeConversation(chatId: chatId)
        }
        .sheet(item: $inspectorTarget) { item in
            EditHistorySheetView(target: item)
                .presentationDetents([.medium, .large])
        }
    }

    private func composerBar(palette: MonetPalette) -> some View {
        VStack(spacing: 6) {
            if let reply = replyTarget {
                HStack(spacing: 10) {
                    Rectangle()
                        .fill(palette.primary)
                        .frame(width: 3, height: 30)
                        .clipShape(Capsule())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ответ: \(reply.senderName)")
                            .font(.caption.bold())
                            .foregroundStyle(palette.primary)
                        Text(reply.text.isEmpty ? (reply.mediaBadge ?? "Медиа") : reply.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        replyTarget = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .hybridSurface(.materialTonal, cornerRadius: 18)
                .padding(.horizontal, 12)
            }

            HStack(spacing: 10) {
                TextField("Сообщение…", text: $draftText, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .hybridSurface(.liquidChrome, cornerRadius: 22)

                Button {
                    let txt = draftText
                    let rId = replyTarget?.id
                    draftText = ""
                    replyTarget = nil
                    tg.sendTextMessage(chatId: chatId, text: txt, replyToMessageId: rId)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(palette.onPrimary)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(palette.primary))
                        .shadow(color: palette.primary.opacity(0.35), radius: 8, x: 0, y: 4)
                }
                .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.ultraThinMaterial.opacity(0.45))
    }
}

private struct MessageBubbleRow: View {
    let msg: ChatDisplayMessage
    let photoPath: String?
    let replyPreview: ChatDisplayMessage?
    let palette: MonetPalette
    let cornerRadius: CGFloat
    let onInspect: () -> Void
    let onReply: () -> Void

    var body: some View {
        HStack {
            if msg.isOutgoing { Spacer(minLength: 44) }

            VStack(alignment: msg.isOutgoing ? .trailing : .leading, spacing: 6) {
                if !msg.isOutgoing && !msg.senderName.isEmpty {
                    Text(msg.senderName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(palette.primary)
                }

                if let reply = replyPreview {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(msg.isOutgoing ? palette.outgoingBubbleText.opacity(0.75) : palette.primary)
                            .frame(width: 2.5, height: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(reply.senderName)
                                .font(.caption2.bold())
                            Text(reply.text.isEmpty ? (reply.mediaBadge ?? "Медиа") : reply.text)
                                .font(.caption2)
                                .lineLimit(1)
                                .opacity(0.85)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.10)))
                }

                if let path = photoPath, let uiImg = UIImage(contentsOfFile: path) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: 240, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: max(12, cornerRadius - 5), style: .continuous))
                } else if let badge = msg.mediaBadge {
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.14)))
                }

                if !msg.text.isEmpty {
                    Text(msg.text)
                        .font(.system(size: 15.5))
                        .foregroundStyle(msg.isOutgoing ? palette.outgoingBubbleText : .primary)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 6) {
                    if msg.isDeleted || msg.editCount > 0 {
                        Button(action: onInspect) {
                            HStack(spacing: 4) {
                                if msg.isDeleted {
                                    Text("🗑 Удалено")
                                }
                                if msg.editCount > 0 {
                                    Text("✎ \(msg.editCount)")
                                }
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(msg.isDeleted ? palette.deletedText : palette.editedText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule()
                                    .fill(msg.isDeleted ? palette.deletedFill : palette.editedFill)
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.32), lineWidth: 0.8))
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    Text(formatTime(msg.date))
                        .font(.system(size: 11, design: .rounded).monospacedDigit())
                        .opacity(0.72)

                    if msg.isOutgoing {
                        Text(msg.isSending ? "⏳" : (msg.isRead ? "✓✓" : "✓"))
                            .font(.system(size: 11, weight: .bold))
                            .opacity(0.85)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            // Alternating Hybrid Architecture: Outgoing = Material You Tonal, Incoming = Liquid Glass Chrome!
            .hybridSurface(msg.isOutgoing ? .outgoingBubble : .liquidChrome, cornerRadius: cornerRadius)
            .contextMenu {
                Button {
                    onReply()
                } label: {
                    Label("Ответить", systemImage: "arrowshape.turn.up.left")
                }
                if !msg.text.isEmpty {
                    Button {
                        UIPasteboard.general.string = msg.text
                    } label: {
                        Label("Скопировать текст", systemImage: "doc.on.doc")
                    }
                }
                Button {
                    onInspect()
                } label: {
                    Label("История правок / инспектор", systemImage: "clock.arrow.circlepath")
                }
            }

            if !msg.isOutgoing { Spacer(minLength: 44) }
        }
    }

    private func formatTime(_ unix: Int) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }
}
