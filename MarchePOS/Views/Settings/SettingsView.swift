import PhotosUI
import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @Environment(CardTerminalManager.self) private var terminal
    @Environment(SubscriptionManager.self) private var subscriptions

    @State private var logoItem: PhotosPickerItem? = nil
    @State private var showPaywall = false
    @State private var showDemoConfirm = false

    var body: some View {
        @Bindable var bindableSettings = settings

        NavigationStack {
            Form {
                // Pro status banner
                Section {
                    Button {
                        showPaywall = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: subscriptions.isPro ? "checkmark.seal.fill" : "crown.fill")
                                .font(.title2)
                                .foregroundStyle(subscriptions.isPro ? .green : settings.accentPalette.primaryColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(subscriptions.isPro ? String(localized: "pro.activeTitle") : String(localized: "pro.title"))
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(subscriptions.isPro ? String(localized: "pro.activeSubtitle") : String(localized: "pro.bannerSubtitle"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !subscriptions.isPro {
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Shop branding
                Section(String(localized: "settings.shopSection")) {
                    HStack(spacing: 14) {
                        PhotosPicker(selection: $logoItem, matching: .images) {
                            ShopAvatarView(logoData: settings.shopLogoData, palette: settings.accentPalette, size: 56)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            TextField(String(localized: "settings.shopNamePlaceholder"), text: $bindableSettings.shopName)
                                .font(.headline)
                            TextField(String(localized: "settings.ownerNamePlaceholder"), text: $bindableSettings.ownerName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    TextField(String(localized: "settings.siretPlaceholder"), text: $bindableSettings.siretOrBusinessID)

                    if settings.shopLogoData != nil {
                        Button(String(localized: "settings.removeLogo"), role: .destructive) {
                            settings.shopLogoData = nil
                            logoItem = nil
                        }
                    }
                }

                // Appearance & Currency
                Section(String(localized: "settings.appearanceSection")) {
                    Picker(String(localized: "settings.accentColor"), selection: $bindableSettings.accentPalette) {
                        ForEach(AccentPalette.allCases) { option in
                            HStack {
                                Circle().fill(option.primaryColor).frame(width: 12, height: 12)
                                Text(option.localizedName)
                            }
                            .tag(option)
                        }
                    }

                    Picker(String(localized: "settings.currency"), selection: $bindableSettings.currencyCode) {
                        ForEach(AppSettings.supportedCurrencies, id: \.self) { code in
                            Text(code).tag(code)
                        }
                    }

                    Toggle(String(localized: "settings.haptics"), isOn: $bindableSettings.hapticsEnabled)
                }

                // Multi-Terminal Card Payment Settings
                Section {
                    NavigationLink {
                        TerminalsSettingsView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: terminal.selectedProvider.systemImage)
                                .foregroundStyle(settings.accentPalette.primaryColor)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("terminal.sectionTitle")
                                    .font(.subheadline.weight(.medium))
                                Text(terminal.selectedProvider.localizedTitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if terminal.isExternalTerminalActive {
                                Text(terminal.isActiveConnected ? String(localized: "terminal.connected") : String(localized: "terminal.disconnected"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(terminal.isActiveConnected ? .green : .orange)
                            }
                        }
                    }
                } header: {
                    Text("terminal.sectionTitle")
                } footer: {
                    Text("terminal.settingsFooter")
                }

                // iCloud Sync Status
                Section(String(localized: "settings.syncSection")) {
                    HStack {
                        Label("settings.icloudSync", systemImage: "icloud.fill")
                        Spacer()
                        Text(settings.isCloudSyncEnabled ? String(localized: "settings.icloudActive") : String(localized: "settings.localOnly"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(settings.isCloudSyncEnabled ? .green : .secondary)
                    }
                }

                // Legal / Micro-entrepreneur notice & Links
                Section {
                    Toggle(String(localized: "settings.vatExemptToggle"), isOn: $bindableSettings.showVatExemptionMention)
                    Link(destination: AppLinks.privacyPolicy) {
                        Label("legal.privacyPolicy", systemImage: "hand.raised.fill")
                    }
                    Link(destination: AppLinks.termsOfUse) {
                        Label("legal.termsOfUse", systemImage: "doc.text.fill")
                    }
                    Link(destination: AppLinks.support) {
                        Label("legal.support", systemImage: "questionmark.circle.fill")
                    }
                } header: {
                    Text("settings.legalSection")
                } footer: {
                    Text("legal.nf525Disclaimer")
                }

                #if DEBUG
                // Demo Data (DEBUG only to protect production merchant sales)
                Section(String(localized: "settings.toolsSection")) {
                    Button {
                        showDemoConfirm = true
                    } label: {
                        Label("settings.loadDemo", systemImage: "sparkles")
                    }
                }
                #endif
            }
            .navigationTitle("settings.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onChange(of: logoItem) { _, newItem in
                Task {
                    if let raw = try? await newItem?.loadTransferable(type: Data.self),
                       let uiImage = UIImage(data: raw),
                       let compressed = uiImage.jpegData(compressionQuality: 0.75) {
                        settings.shopLogoData = compressed
                    }
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .confirmationDialog(String(localized: "settings.loadDemoConfirmTitle"), isPresented: $showDemoConfirm) {
                Button(String(localized: "settings.loadDemoConfirmAction")) {
                    SampleDataService.seedDemoData(in: modelContext, clearExisting: true)
                    HapticService.success(enabled: settings.hapticsEnabled)
                }
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("settings.loadDemoConfirmMessage")
            }
        }
    }
}
