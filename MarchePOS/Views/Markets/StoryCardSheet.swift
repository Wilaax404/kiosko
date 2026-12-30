import SwiftUI

enum StoryCardStyle: String, CaseIterable, Identifiable {
    case brand
    case editorial
    case midnight

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .brand: return String(localized: "story.style.brand")
        case .editorial: return String(localized: "story.style.editorial")
        case .midnight: return String(localized: "story.style.midnight")
        }
    }
}

struct StoryCardSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    let session: MarketSession

    @State private var style: StoryCardStyle = .brand
    @State private var hideAmounts: Bool = true
    @State private var customMessage: String = String(localized: "story.defaultThanks")
    @State private var sharePayload: SharePayload? = nil

    private var topProducts: [(name: String, quantity: Int, revenue: Double)] {
        Array(session.productBreakdown().prefix(3)).map { ($0.name, $0.quantity, $0.revenue) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Live 9:16 Story Preview
                    storyCardCanvas
                        .frame(width: 270, height: 480)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
                        .padding(.top, 6)

                    // Style picker
                    Picker("", selection: $style) {
                        ForEach(StoryCardStyle.allCases) { s in
                            Text(s.localizedTitle).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)

                    // Customization options
                    VStack(spacing: 12) {
                        Toggle(String(localized: "story.hideAmounts"), isOn: $hideAmounts)
                            .font(.subheadline.weight(.medium))

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("story.messageLabel")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField(String(localized: "story.defaultThanks"), text: $customMessage)
                                .padding(10)
                                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                    Button {
                        renderAndShare()
                    } label: {
                        Label("story.shareAction", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.accentPalette.primaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("story.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { dismiss() }
                }
            }
            .sheet(item: $sharePayload) { payload in
                ActivityShareSheet(items: [payload.url])
            }
        }
    }

    private var storyCardCanvas: some View {
        let isLight = style == .editorial
        let primaryText: Color = isLight ? Color(hex: "#1F1B18") : .white
        let secondaryText: Color = isLight ? Color(hex: "#6B615A") : .white.opacity(0.82)
        let tileFill: Color = isLight ? Color(hex: "#F2ECE6") : .white.opacity(0.16)

        return ZStack {
            // Background
            Group {
                switch style {
                case .brand:
                    LinearGradient(
                        colors: [settings.accentPalette.primaryColor, settings.accentPalette.secondaryColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                case .editorial:
                    Color(hex: "#FAF6F1")
                case .midnight:
                    LinearGradient(
                        colors: [Color(hex: "#161822"), Color(hex: "#262B3D")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }

            // Subtle decorative circles
            Circle()
                .fill((isLight ? settings.accentPalette.primaryColor : Color.white).opacity(0.08))
                .frame(width: 210, height: 210)
                .offset(x: 110, y: -200)

            Circle()
                .fill((isLight ? settings.accentPalette.secondaryColor : Color.white).opacity(0.07))
                .frame(width: 170, height: 170)
                .offset(x: -105, y: 210)

            VStack(spacing: 16) {
                // Shop identity
                VStack(spacing: 8) {
                    ShopAvatarView(logoData: settings.shopLogoData, palette: settings.accentPalette, size: 54)
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .stroke(.white.opacity(0.35), lineWidth: 1.5)
                        )
                    Text(settings.displayShopName.uppercased())
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(1.4)
                        .foregroundStyle(secondaryText)
                }

                // Market title & date
                VStack(spacing: 4) {
                    Text(session.name)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(primaryText)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    let dateStr = session.date.formatted(date: .abbreviated, time: .omitted)
                    Text(session.location.isEmpty ? dateStr : "\(session.location) · \(dateStr)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(secondaryText)
                }

                // Highlight metric block
                VStack(spacing: 6) {
                    if hideAmounts {
                        Text("\(session.salesCount)")
                            .font(.system(size: 46, weight: .heavy, design: .rounded))
                            .foregroundStyle(isLight ? settings.accentPalette.primaryColor : .white)
                        Text(String(localized: "story.clientsServed"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(secondaryText)
                    } else {
                        Text(settings.formatCurrency(session.grossRevenue))
                            .font(.system(size: 36, weight: .heavy, design: .rounded))
                            .foregroundStyle(isLight ? settings.accentPalette.primaryColor : .white)
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text("\(session.salesCount) \(session.salesCount > 1 ? String(localized: "market.salesPlural") : String(localized: "market.saleSingular")) · \(String(localized: "market.netShort")): \(settings.formatCurrency(session.netProfit))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(secondaryText)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .padding(.horizontal, 12)
                .background(tileFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Top 3 favorites
                if !topProducts.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(String(localized: "story.topFavorites").uppercased())
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(secondaryText)

                        ForEach(Array(topProducts.enumerated()), id: \.offset) { idx, item in
                            HStack(spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(isLight ? .white : settings.accentPalette.primaryColor)
                                    .frame(width: 18, height: 18)
                                    .background(isLight ? settings.accentPalette.primaryColor : .white, in: Circle())
                                Text(item.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(primaryText)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(item.quantity)×")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(secondaryText)
                            }
                        }
                    }
                    .padding(14)
                    .background(tileFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                Spacer(minLength: 4)

                // Thank you line + discreet Kiosko watermark
                VStack(spacing: 8) {
                    if !customMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(customMessage)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(primaryText)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }

                    HStack(spacing: 5) {
                        Image(systemName: "storefront.fill")
                            .font(.system(size: 9))
                        Text("Kiosko")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(secondaryText.opacity(0.85))
                }
            }
            .padding(22)
        }
    }

    @MainActor
    private func renderAndShare() {
        // Render at 4x scale of 270×480 = crisp 1080×1920 HD Instagram Story PNG
        let renderer = ImageRenderer(
            content: storyCardCanvas
                .frame(width: 270, height: 480)
                .clipped()
        )
        renderer.scale = 4.0

        guard let image = renderer.uiImage,
              let pngData = image.pngData() else { return }

        if let dir = try? ExportService.exportDirectory() {
            let url = dir.appendingPathComponent("Story_Kiosko_\(Int(Date().timeIntervalSince1970)).png")
            if (try? pngData.write(to: url, options: [.atomic, .completeFileProtection])) != nil {
                HapticService.success(enabled: settings.hapticsEnabled)
                sharePayload = SharePayload(url: url)
            }
        }
    }
}
