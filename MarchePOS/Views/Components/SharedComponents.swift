import SwiftUI

struct MetricTile: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var icon: String? = nil
    var valueColor: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct StockPill: View {
    let remaining: Int
    let brought: Int

    private var tint: Color {
        if remaining == 0 { return .red }
        if remaining <= 3 { return .orange }
        return .green
    }

    var body: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            Text(remaining == 0 ? String(localized: "stock.soldOut") : "\(remaining)/\(brought)")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tint.opacity(0.14), in: Capsule())
        .foregroundStyle(tint)
    }
}

struct ShopAvatarView: View {
    let logoData: Data?
    let palette: AccentPalette
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let data = logoData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [palette.primaryColor, palette.secondaryColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "storefront.fill")
                        .font(.system(size: size * 0.44, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct ProBadge: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Text("PRO")
            .font(.caption2.weight(.heavy))
            .tracking(0.6)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(settings.accentPalette.primaryColor.opacity(0.16), in: Capsule())
            .foregroundStyle(settings.accentPalette.primaryColor)
    }
}

struct SharePayload: Identifiable {
    let id = UUID()
    let url: URL
}
