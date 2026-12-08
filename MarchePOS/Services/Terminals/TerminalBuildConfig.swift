import Foundation

/// Developer-level credentials injected at build time via `Info.plist` (or `.xcconfig`).
/// End users NEVER have to type an Affiliate Key, Client ID, or Backend URL.
enum TerminalBuildConfig {
    static var sumUpAffiliateKey: String {
        infoValue(forKey: "KIOSKO_SUMUP_AFFILIATE_KEY")
    }

    static var stripeBackendURL: String {
        infoValue(forKey: "KIOSKO_STRIPE_BACKEND_URL")
    }

    static var stripeDefaultLocationID: String {
        infoValue(forKey: "KIOSKO_STRIPE_LOCATION_ID")
    }

    static var zettleClientID: String {
        infoValue(forKey: "KIOSKO_ZETTLE_CLIENT_ID")
    }

    static var zettleCallbackURL: String {
        let configured = infoValue(forKey: "KIOSKO_ZETTLE_CALLBACK_URL")
        return configured.isEmpty ? "kiosko://zettle-callback" : configured
    }

    private static func infoValue(forKey key: String) -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Ignore unresolved Xcode $(VAR) placeholders
        if raw.hasPrefix("$(") && raw.hasSuffix(")") { return "" }
        return raw
    }
}
