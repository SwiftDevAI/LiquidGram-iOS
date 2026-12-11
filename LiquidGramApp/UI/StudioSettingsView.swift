import SwiftUI

public struct StudioSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var vault = LiquidVaultStore.shared
    @ObservedObject private var tg = TelegramService.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var showDemoDiff: Bool = false
    @State private var showLogoutConfirm: Bool = false

    public init() {}

    public var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)

        NavigationStack {
            ZStack {
                AmbientLiquidBackground()

                ScrollView {
                    VStack(spacing: 16) {
                        // 1. Account Card
                        if let me = tg.currentUser {
                            HStack(spacing: 14) {
                                LiquidGlassEmblem(size: 58, palette: palette)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(me.firstName) \(me.lastName)".trimmingCharacters(in: .whitespaces))
                                        .font(.title3.bold())
                                    if !me.phoneNumber.isEmpty {
                                        Text("+\(me.phoneNumber)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Text("LiquidGram v0.2 · TDLib 1.8.71")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(palette.primary)
                                }
                                Spacer()
                            }
                            .padding(16)
                            .hybridSurface(.liquidChrome, cornerRadius: 24)
                        }

                        // 2. Live Interactive Chat Preview Card
                        VStack(alignment: .leading, spacing: 12) {
                            Text("ЖИВОЕ ПРЕВЬЮ · LIQUID GLASS × MATERIAL YOU")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.secondary)

                            // Incoming Liquid Glass bubble
                            HStack {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Скидываю инсайд — через секунду удалю у всех 👀")
                                        .font(.subheadline)
                                    HStack(spacing: 6) {
                                        Text("🗑 Удалено")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(palette.deletedText)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(palette.deletedFill))
                                        Text("16:40")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .hybridSurface(.liquidChrome, cornerRadius: CGFloat(settings.bubbleCornerRadius))
                                Spacer(minLength: 32)
                            }

                            // Outgoing Material You tonal bubble
                            HStack {
                                Spacer(minLength: 32)
                                VStack(alignment: .trailing, spacing: 6) {
                                    Text("Встречаемся в 20:30 у стеклянного атриума ✨")
                                        .font(.subheadline)
                                        .foregroundStyle(palette.outgoingBubbleText)
                                    HStack(spacing: 6) {
                                        Button {
                                            seedDemoHistory()
                                            showDemoDiff = true
                                        } label: {
                                            Text("✎ 1 · дифф")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundStyle(palette.editedText)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Capsule().fill(palette.editedFill))
                                        }
                                        Text("16:41 ✓✓")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(palette.outgoingBubbleText.opacity(0.8))
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .hybridSurface(.outgoingBubble, cornerRadius: CGFloat(settings.bubbleCornerRadius))
                            }
                        }
                        .padding(16)
                        .hybridSurface(.materialTonal, cornerRadius: 26)

                        // 3. Visual Engine Controls (Liquid Chrome Card)
                        VStack(alignment: .leading, spacing: 14) {
                            Text("ВИЗУАЛЬНЫЙ ДВИЖОК")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.secondary)

                            Picker("Режим стиля", selection: $settings.visualMode) {
                                ForEach(LGVisualStyleMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)

                            // Monet Seed Swatches
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(MonetSeedPreset.allCases) { preset in
                                        let p = MonetPalette(preset: preset, colorScheme: colorScheme)
                                        let active = (settings.seedPreset == preset)
                                        Button {
                                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                                settings.seedPreset = preset
                                            }
                                        } label: {
                                            HStack(spacing: 6) {
                                                Circle()
                                                    .fill(p.primary)
                                                    .frame(width: 14, height: 14)
                                                Text(preset.rawValue)
                                                    .font(.caption.weight(.bold))
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(
                                                Capsule()
                                                    .fill(active ? p.primary.opacity(0.24) : .white.opacity(0.07))
                                                    .overlay(
                                                        Capsule().strokeBorder(active ? p.primary : .white.opacity(0.18), lineWidth: 1.2)
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Преломление стекла (Liquid Blur): \(Int(settings.glassBlurOpacity * 100))%")
                                    .font(.caption.weight(.medium))
                                Slider(value: $settings.glassBlurOpacity, in: 0.30...1.0)
                                    .tint(palette.primary)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Блик иридисцентной грани: \(Int(settings.specularRimStrength * 100))%")
                                    .font(.caption.weight(.medium))
                                Slider(value: $settings.specularRimStrength, in: 0.15...1.0)
                                    .tint(palette.primary)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Скругление сообщений: \(Int(settings.bubbleCornerRadius)) pt")
                                    .font(.caption.weight(.medium))
                                Slider(value: $settings.bubbleCornerRadius, in: 12...26, step: 1)
                                    .tint(palette.primary)
                            }
                        }
                        .padding(16)
                        .hybridSurface(.liquidChrome, cornerRadius: 26)

                        // 4. Privacy & LiquidVault Settings (Material Tonal Card)
                        VStack(alignment: .leading, spacing: 14) {
                            Text("ПРИВАТНОСТЬ И LIQUIDVAULT")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.secondary)

                            Toggle(isOn: $settings.antiDeleteEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Сохранять удалённые сообщения")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Оставляет удалённые сообщения в чате с бейджем «🗑 Удалено»")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(palette.primary)

                            Toggle(isOn: $settings.editHistoryEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("История изменений (Anti-Edit)")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Записывает все версии текста и подсвечивает дифф по тапу на «✎»")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(palette.primary)

                            Toggle(isOn: $settings.ghostReadMode) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Режим нечиталки (Ghost Read)")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Не отправлять статус прочтения «✓✓» при открытии диалога")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(palette.primary)

                            Divider()

                            Text(String(
                                format: "📊 Спасено удалённых: %d · Изменено сообщений: %d (версий: %d) · База SQLite: %.1f КБ",
                                vault.rescuedCount,
                                vault.editedMessagesCount,
                                vault.totalRevisionsCount,
                                vault.databaseFileSizeKB
                            ))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)

                            Button(role: .destructive) {
                                vault.clearAll()
                            } label: {
                                Label("Очистить локальную базу LiquidVault", systemImage: "trash")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .padding(16)
                        .hybridSurface(.materialTonal, cornerRadius: 26)

                        // 5. Logout
                        Button(role: .destructive) {
                            showLogoutConfirm = true
                        } label: {
                            Text("Выйти из аккаунта Telegram")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .hybridSurface(.liquidChrome, cornerRadius: 20)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 108)
                }
            }
            .navigationTitle("Studio")
            .sheet(isPresented: $showDemoDiff) {
                EditHistorySheetView(
                    target: MessageInspectorTarget(
                        chatId: -999,
                        messageId: 777001,
                        currentText: "Встречаемся в 20:30 у стеклянного атриума ✨"
                    )
                )
                .presentationDetents([.medium, .large])
            }
            .confirmationDialog("Выйти из аккаунта Telegram?", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) {
                    tg.logOutAccount()
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }

    private func seedDemoHistory() {
        let now = Date().timeIntervalSince1970
        vault.recordSnapshot(
            chatId: -999,
            messageId: 777001,
            text: "Встречаемся в 19:00 у старого входа",
            timestamp: now - 300
        )
        vault.recordSnapshot(
            chatId: -999,
            messageId: 777001,
            text: "Встречаемся в 20:30 у стеклянного атриума ✨",
            timestamp: now - 30
        )
    }
}
