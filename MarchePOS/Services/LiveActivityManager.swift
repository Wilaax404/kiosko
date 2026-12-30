import ActivityKit
import Foundation

@MainActor
enum MarketLiveActivityManager {
    static func sync(session: MarketSession?, settings: AppSettings) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        guard let session, session.isOpen else {
            endAll()
            return
        }

        let desiredAttributes = MarketActivityAttributes(
            marketName: session.name,
            shopName: settings.displayShopName,
            accentHex: settings.accentPalette.hex
        )

        let state = MarketActivityAttributes.ContentState(
            grossRevenue: session.grossRevenue,
            netProfit: session.netProfit,
            salesCount: session.salesCount,
            revenueGoal: session.revenueGoal,
            goalProgress: session.goalProgress,
            isBreakEvenReached: session.isBreakEvenReached,
            currencyCode: settings.currencyCode
        )

        if let existing = Activity<MarketActivityAttributes>.activities.first {
            // ActivityAttributes are immutable in ActivityKit; recreate if market/shop/accent changed.
            if existing.attributes.marketName == desiredAttributes.marketName,
               existing.attributes.shopName == desiredAttributes.shopName,
               existing.attributes.accentHex == desiredAttributes.accentHex {
                Task {
                    await existing.update(ActivityContent(state: state, staleDate: nil))
                }
            } else {
                Task {
                    for activity in Activity<MarketActivityAttributes>.activities {
                        await activity.end(nil, dismissalPolicy: .immediate)
                    }
                    _ = try? Activity<MarketActivityAttributes>.request(
                        attributes: desiredAttributes,
                        content: ActivityContent(state: state, staleDate: nil),
                        pushType: nil
                    )
                }
            }
        } else {
            _ = try? Activity<MarketActivityAttributes>.request(
                attributes: desiredAttributes,
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
        }
    }

    static func endAll() {
        for activity in Activity<MarketActivityAttributes>.activities {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
