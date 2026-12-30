import SwiftUI
import SwiftData

struct OnboardingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @State private var step = 0
    @State private var shopName = ""
    @State private var ownerName = ""
    @State private var loadSampleData = false

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    var body: some View {
        @Bindable var bindableSettings = settings

        VStack(spacing: 0) {
            TabView(selection: $step) {
                welcomeStep.tag(0)
                setupStep(palette: $bindableSettings.accentPalette, currency: $bindableSettings.currencyCode).tag(1)
                readyStep.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: step)

            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { idx in
                        Capsule()
                            .fill(idx == step ? settings.accentPalette.primaryColor : Color.secondary.opacity(0.25))
                            .frame(width: idx == step ? 26 : 8, height: 8)
                            .animation(.spring(response: 0.3), value: step)
                    }
                }

                Button {
                    dismissKeyboard()
                    HapticService.light(enabled: settings.hapticsEnabled)
                    if step < 2 {
                        step += 1
                    } else {
                        completeOnboarding()
                    }
                } label: {
                    Text(step == 2 ? String(localized: "onboarding.start") : String(localized: "onboarding.continue"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                .buttonStyle(.borderedProminent)
                .tint(settings.accentPalette.primaryColor)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if step < 2 {
                    Button(String(localized: "onboarding.skip")) {
                        dismissKeyboard()
                        completeOnboarding()
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private var welcomeStep: some View {
        ScrollView {
            VStack(spacing: 24) {
                ShopAvatarView(logoData: settings.shopLogoData, palette: settings.accentPalette, size: 96)
                    .shadow(color: settings.accentPalette.primaryColor.opacity(0.28), radius: 18, y: 8)
                    .padding(.top, 28)

                VStack(spacing: 10) {
                    Text("onboarding.welcome.title")
                        .font(.largeTitle.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("onboarding.welcome.subtitle")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 14) {
                    featureRow(icon: "wifi.slash", title: String(localized: "onboarding.feature.offline"), subtitle: String(localized: "onboarding.feature.offlineDesc"))
                    featureRow(icon: "chart.line.uptrend.xyaxis", title: String(localized: "onboarding.feature.profit"), subtitle: String(localized: "onboarding.feature.profitDesc"))
                    featureRow(icon: "shippingbox.fill", title: String(localized: "onboarding.feature.stock"), subtitle: String(localized: "onboarding.feature.stockDesc"))
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }

    private func setupStep(palette: Binding<AccentPalette>, currency: Binding<String>) -> some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    Text("onboarding.setup.title")
                        .font(.title.weight(.bold))
                    Text("onboarding.setup.subtitle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 24)

                VStack(spacing: 14) {
                    TextField(String(localized: "settings.shopNamePlaceholder"), text: $shopName)
                        .textFieldStyle(.plain)
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                    TextField(String(localized: "settings.ownerNamePlaceholder"), text: $ownerName)
                        .textFieldStyle(.plain)
                        .padding(14)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

                    HStack {
                        Text("settings.currency")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Picker("", selection: currency) {
                            ForEach(AppSettings.supportedCurrencies, id: \.self) { code in
                                Text(code).tag(code)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("settings.accentColor")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(AccentPalette.allCases) { option in
                            Button {
                                palette.wrappedValue = option
                                HapticService.light(enabled: settings.hapticsEnabled)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(option.primaryColor)
                                        .frame(width: 18, height: 18)
                                    Text(option.localizedName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color(.secondarySystemGroupedBackground))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(palette.wrappedValue == option ? option.primaryColor : .clear, lineWidth: 2)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }

    private var readyStep: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 68))
                    .foregroundStyle(settings.accentPalette.primaryColor)
                    .padding(.top, 36)

                VStack(spacing: 10) {
                    Text("onboarding.ready.title")
                        .font(.largeTitle.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("onboarding.ready.subtitle")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Toggle(isOn: $loadSampleData) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("onboarding.demoToggle.title")
                            .font(.subheadline.weight(.semibold))
                        Text("onboarding.demoToggle.subtitle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }

    private func featureRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(settings.accentPalette.primaryColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func completeOnboarding() {
        let trimmedShop = shopName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedOwner = ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedShop.isEmpty { settings.shopName = trimmedShop }
        if !trimmedOwner.isEmpty { settings.ownerName = trimmedOwner }
        if loadSampleData {
            SampleDataService.seedDemoData(in: modelContext, settings: settings)
        }
        settings.hasCompletedOnboarding = true
    }
}
