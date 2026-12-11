import SwiftUI
import CoreImage.CIFilterBuiltins

public struct AuthFlowView: View {
    @ObservedObject private var tg = TelegramService.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var phoneNumber: String = "+"
    @State private var verificationCode: String = ""
    @State private var password2FA: String = ""
    @State private var firstName: String = ""
    @State private var lastName: String = ""

    @State private var draftApiId: String = ""
    @State private var draftApiHash: String = ""
    @State private var showManualApiSheet: Bool = false

    public init() {}

    public var body: some View {
        let palette = MonetPalette(preset: settings.seedPreset, colorScheme: colorScheme)

        ZStack {
            AmbientLiquidBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    Spacer(minLength: 26)

                    LiquidGlassEmblem(size: 112, palette: palette)

                    VStack(spacing: 6) {
                        Text("LiquidGram")
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                        Text("Liquid Glass × Material You · Anti-Delete")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    if let err = tg.authError, !err.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(err)
                                .font(.footnote.weight(.medium))
                                .multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(palette.deletedText)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(palette.deletedFill)
                        )
                    }

                    authCard(palette: palette)

                    // Color preset quick bar right on the welcome screen
                    HStack(spacing: 10) {
                        ForEach(MonetSeedPreset.allCases) { preset in
                            let p = MonetPalette(preset: preset, colorScheme: colorScheme)
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                                    settings.seedPreset = preset
                                }
                            } label: {
                                Circle()
                                    .fill(p.primary)
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.white.opacity(settings.seedPreset == preset ? 0.95 : 0.25),
                                                          lineWidth: settings.seedPreset == preset ? 2.5 : 1)
                                    )
                                    .scaleEffect(settings.seedPreset == preset ? 1.15 : 1.0)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 14)
                    .hybridSurface(.liquidChrome, cornerRadius: 22)

                    if tg.authStep != .needsApiKeys {
                        Button {
                            draftApiId = settings.customApiId
                            draftApiHash = settings.customApiHash
                            showManualApiSheet = true
                        } label: {
                            Label(
                                settings.hasEmbeddedBuildSecrets
                                    ? "API ключи из GitHub Secrets активны ✓"
                                    : "Настроить API_ID / API_HASH",
                                systemImage: "key.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        }
                        .padding(.top, 4)
                    }

                    Spacer(minLength: 32)
                }
                .padding(.horizontal, 22)
            }
        }
        .sheet(isPresented: $showManualApiSheet) {
            NavigationStack {
                Form {
                    Section("Ключи my.telegram.org (опционально)") {
                        TextField("API_ID (число)", text: $draftApiId)
                            .keyboardType(.numberPad)
                        TextField("API_HASH", text: $draftApiHash)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Section {
                        Button("Сохранить и применить") {
                            settings.customApiId = draftApiId
                            settings.customApiHash = draftApiHash
                            showManualApiSheet = false
                            tg.submitTdlibParametersIfAvailable()
                        }
                        if !settings.customApiId.isEmpty {
                            Button("Сбросить на ключи из GitHub Secrets", role: .destructive) {
                                settings.customApiId = ""
                                settings.customApiHash = ""
                                showManualApiSheet = false
                                tg.submitTdlibParametersIfAvailable()
                            }
                        }
                    }
                }
                .navigationTitle("Telegram API")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть") { showManualApiSheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    @ViewBuilder
    private func authCard(palette: MonetPalette) -> some View {
        VStack(spacing: 16) {
            switch tg.authStep {
            case .initializing:
                ProgressView()
                    .controlSize(.large)
                Text("Подключение к TDLib…")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

            case .needsApiKeys:
                VStack(alignment: .leading, spacing: 12) {
                    Text("Введите API_ID и API_HASH")
                        .font(.headline)
                    Text("Ключи можно задать в GitHub Secrets (`API_ID` и `API_HASH`) или ввести прямо здесь с my.telegram.org.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("API_ID (например 12345678)", text: $draftApiId)
                        .keyboardType(.numberPad)
                        .padding(13)
                        .hybridSurface(.materialTonal, cornerRadius: 16)

                    TextField("API_HASH (32 символа)", text: $draftApiHash)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(13)
                        .hybridSurface(.materialTonal, cornerRadius: 16)

                    primaryActionButton(title: "Подключиться к Telegram", palette: palette) {
                        settings.customApiId = draftApiId
                        settings.customApiHash = draftApiHash
                        tg.submitTdlibParametersIfAvailable()
                    }
                }

            case .waitPhone:
                VStack(alignment: .leading, spacing: 14) {
                    Text("Вход в аккаунт Telegram")
                        .font(.title3.bold())

                    Text("Введите ваш номер телефона в международном формате")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("+998 90 123 45 67", text: $phoneNumber)
                        .keyboardType(.phonePad)
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .padding(14)
                        .hybridSurface(.materialTonal, cornerRadius: 16)

                    primaryActionButton(title: "Получить код", palette: palette) {
                        tg.sendPhoneNumber(phoneNumber)
                    }

                    Button {
                        tg.requestQrLogin()
                    } label: {
                        HStack {
                            Image(systemName: "qrcode")
                            Text("Войти по QR-коду с другого устройства")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                }

            case .waitQrConfirmation(let link):
                VStack(spacing: 14) {
                    Text("Вход по QR-коду")
                        .font(.title3.bold())
                    Text("Откройте Telegram на другом устройстве → Настройки → Устройства → Подключить устройство")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    if let qrImg = generateQRCode(from: link) {
                        Image(uiImage: qrImg)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 200, height: 200)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white))
                    }
                }

            case .waitCode(let summary):
                VStack(alignment: .leading, spacing: 14) {
                    Text("Код подтверждения")
                        .font(.title3.bold())
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("12345", text: $verificationCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.system(size: 24, weight: .bold, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .padding(14)
                        .hybridSurface(.materialTonal, cornerRadius: 16)

                    primaryActionButton(title: "Подтвердить код", palette: palette) {
                        tg.submitAuthCode(verificationCode)
                    }
                }

            case .waitPassword(let hint):
                VStack(alignment: .leading, spacing: 14) {
                    Text("Облачный пароль (2FA)")
                        .font(.title3.bold())
                    if !hint.isEmpty {
                        Text("Подсказка: \(hint)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    SecureField("Введите облачный пароль", text: $password2FA)
                        .padding(14)
                        .hybridSurface(.materialTonal, cornerRadius: 16)

                    primaryActionButton(title: "Войти в LiquidGram", palette: palette) {
                        tg.submit2FAPassword(password2FA)
                    }
                }

            case .waitRegistration:
                VStack(alignment: .leading, spacing: 14) {
                    Text("Регистрация профиля")
                        .font(.title3.bold())
                    TextField("Имя", text: $firstName)
                        .padding(14)
                        .hybridSurface(.materialTonal, cornerRadius: 16)
                    TextField("Фамилия (необязательно)", text: $lastName)
                        .padding(14)
                        .hybridSurface(.materialTonal, cornerRadius: 16)
                    primaryActionButton(title: "Завершить вход", palette: palette) {
                        tg.submitRegistration(firstName: firstName, lastName: lastName)
                    }
                }

            case .ready:
                ProgressView()
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .hybridSurface(.liquidChrome, cornerRadius: 28)
    }

    private func primaryActionButton(title: String, palette: MonetPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if tg.isBusy {
                    ProgressView()
                        .tint(palette.onPrimary)
                }
                Text(title)
                    .font(.headline)
            }
            .foregroundStyle(palette.onPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.primary)
            )
        }
        .disabled(tg.isBusy)
    }

    private func generateQRCode(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImg = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cgImg)
    }
}
