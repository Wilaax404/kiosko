import SwiftUI

struct TerminalsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(CardTerminalManager.self) private var terminal

    @State private var isConnecting = false
    @State private var showDebugConfig = false

    private var visibleProviders: [TerminalProviderKind] {
        var all: [TerminalProviderKind] = [.manual, .sumup]
        // Tap to Pay on iPhone is only supported on iPhone (not iPad).
        if UIDevice.current.userInterfaceIdiom == .phone {
            all.append(.stripeTapToPay)
        }
        #if DEBUG
        return all
        #else
        // In App Store Release builds, only display terminals backed by active
        // build-time credentials so reviewers never hit "Coming soon" placeholders.
        return all.filter { terminal.isReadyForEndUsers($0) }
        #endif
    }

    var body: some View {
        @Bindable var bindableTerminal = terminal

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Friendly non-technical header
                VStack(alignment: .leading, spacing: 6) {
                    Text(visibleProviders.count > 1 ? String(localized: "terminal.ux.headline") : String(localized: "terminal.ux.manualTitle"))
                        .font(.title3.weight(.bold))
                    Text(visibleProviders.count > 1 ? String(localized: "terminal.ux.subheadline") : String(localized: "terminal.ux.manualDesc"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                // Clear, visual cards for each payment option
                VStack(spacing: 12) {
                    ForEach(visibleProviders) { kind in
                        providerCard(for: kind)
                    }
                }

                // Simple 1-2-3 guided steps for the currently selected terminal
                guidedStepsCard

                // Error feedback (clear, human language)
                if let msg = terminal.lastStatusMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(msg)
                            .font(.footnote)
                            .foregroundStyle(.primary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }

                #if DEBUG
                // Developer-only drawer (invisible in App Store Release builds)
                DisclosureGroup("Options développeur (Debug)", isExpanded: $showDebugConfig) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Ces clés sont normalement injectées dans Info.plist au moment du build. Saisis-les ici pour tester SumUp ou Stripe en direct sur ton iPhone :")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("SumUp Affiliate Key").font(.caption.weight(.semibold))
                            TextField("sup_afk_…", text: $bindableTerminal.debugSumUpAffiliateKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(10)
                                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Stripe Worker URL").font(.caption.weight(.semibold))
                            TextField("https://…workers.dev", text: $bindableTerminal.debugStripeBackendURL)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(10)
                                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Stripe Location ID").font(.caption.weight(.semibold))
                            TextField("tml_…", text: $bindableTerminal.debugStripeLocationID)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(10)
                                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                        }

                        Toggle("Lecteur Stripe simulé", isOn: $bindableTerminal.debugStripeSimulatedReader)
                            .font(.subheadline)
                    }
                    .padding(.top, 10)
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                #endif
            }
            .padding(18)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("terminal.sectionTitle")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func providerCard(for kind: TerminalProviderKind) -> some View {
        let isReady = terminal.isReadyForEndUsers(kind)
        let isSelected = terminal.selectedProvider == kind
        let adapter = terminal.adapter(for: kind)

        return VStack(alignment: .leading, spacing: 12) {
            Button {
                guard isReady else { return }
                terminal.selectedProvider = kind
                terminal.lastStatusMessage = nil
                HapticService.light(enabled: settings.hapticsEnabled)
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isSelected ? settings.accentPalette.primaryColor : Color(.tertiarySystemGroupedBackground))
                            .frame(width: 44, height: 44)
                        Image(systemName: kind.systemImage)
                            .font(.title3)
                            .foregroundStyle(isSelected ? .white : (isReady ? .primary : .secondary))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(friendlyTitle(for: kind))
                                .font(.headline)
                                .foregroundStyle(isReady ? .primary : .secondary)

                            Spacer()

                            statusPill(for: kind, isReady: isReady, isConnected: adapter.isConnected)
                        }

                        Text(friendlyDescription(for: kind))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .buttonStyle(.plain)

            // One-tap merchant action buttons when an external reader is selected and ready
            if isSelected && kind != .manual && isReady {
                Divider()

                if adapter.isConnected {
                    HStack(spacing: 10) {
                        Button {
                            Task { await terminal.openActiveReaderSettings() }
                        } label: {
                            Label("terminal.ux.pairReader", systemImage: "wave.3.right")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(settings.accentPalette.primaryColor)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        Button(role: .destructive) {
                            Task { await terminal.disconnectActive() }
                        } label: {
                            Text("terminal.disconnect")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                } else {
                    Button {
                        Task {
                            isConnecting = true
                            _ = await terminal.connectActive()
                            isConnecting = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isConnecting {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "person.badge.key.fill")
                            }
                            Text(connectButtonTitle(for: kind))
                                .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.accentPalette.primaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .disabled(isConnecting)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(isSelected ? settings.accentPalette.primaryColor : .clear, lineWidth: 2)
                )
        )
        .opacity(isReady ? 1 : 0.72)
    }

    @ViewBuilder
    private func statusPill(for kind: TerminalProviderKind, isReady: Bool, isConnected: Bool) -> some View {
        if !isReady {
            Text("terminal.ux.comingSoon")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.16), in: Capsule())
                .foregroundStyle(.secondary)
        } else if kind == .manual {
            Text("terminal.ux.alwaysReady")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.16), in: Capsule())
                .foregroundStyle(.green)
        } else if isConnected {
            Text("terminal.connected")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.16), in: Capsule())
                .foregroundStyle(.green)
        } else {
            Text("terminal.ux.oneTap")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(settings.accentPalette.primaryColor.opacity(0.15), in: Capsule())
                .foregroundStyle(settings.accentPalette.primaryColor)
        }
    }

    private var guidedStepsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("terminal.ux.howItWorks")
                .font(.subheadline.weight(.bold))

            switch terminal.selectedProvider {
            case .manual:
                stepRow(number: 1, text: String(localized: "terminal.ux.manualStep1"))
                stepRow(number: 2, text: String(localized: "terminal.ux.manualStep2"))
                stepRow(number: 3, text: String(localized: "terminal.ux.manualStep3"))
            case .sumup:
                stepRow(number: 1, text: String(localized: "terminal.ux.sumupStep1"))
                stepRow(number: 2, text: String(localized: "terminal.ux.sumupStep2"))
                stepRow(number: 3, text: String(localized: "terminal.ux.sumupStep3"))
            case .stripeTapToPay:
                stepRow(number: 1, text: String(localized: "terminal.ux.tapStep1"))
                stepRow(number: 2, text: String(localized: "terminal.ux.tapStep2"))
                stepRow(number: 3, text: String(localized: "terminal.ux.tapStep3"))
            default:
                EmptyView()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func stepRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(settings.accentPalette.primaryColor, in: Circle())
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func friendlyTitle(for kind: TerminalProviderKind) -> String {
        switch kind {
        case .manual: return String(localized: "terminal.ux.manualTitle")
        case .sumup: return String(localized: "terminal.ux.sumupTitle")
        case .stripeTapToPay: return String(localized: "terminal.ux.tapTitle")
        default: return kind.localizedTitle
        }
    }

    private func friendlyDescription(for kind: TerminalProviderKind) -> String {
        switch kind {
        case .manual: return String(localized: "terminal.ux.manualDesc")
        case .sumup: return String(localized: "terminal.ux.sumupDesc")
        case .stripeTapToPay: return String(localized: "terminal.ux.tapDesc")
        default: return kind.localizedSubtitle
        }
    }

    private func connectButtonTitle(for kind: TerminalProviderKind) -> String {
        switch kind {
        case .sumup: return String(localized: "terminal.ux.connectSumUp")
        case .stripeTapToPay: return String(localized: "terminal.ux.activateTapToPay")
        default: return String(localized: "terminal.connect")
        }
    }
}
