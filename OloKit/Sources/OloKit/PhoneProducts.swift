import Foundation

/// The iPhone app's subscriptions as App Store Connect knows them. They are separate products from
/// the Mac's (a product belongs to one app), mapped to the same plans by helius-olo.io
/// (server/applePurchases.ts), so a plan bought on the phone counts on the web and the Mac too.
/// Prices are never written here: StoreKit supplies them in the buyer's currency.
extension OloProduct {
    public static let phoneStarterMonthly = OloProduct(id: "com.helius.olo.starter.monthly", name: "Olo Starter", tier: "starter", messagesPerMonth: 500, analysesPerMonth: 10)
    public static let phoneGrowthMonthly = OloProduct(id: "com.helius.olo.growth.monthly", name: "Olo Growth", tier: "growth", messagesPerMonth: 5_000, analysesPerMonth: 100)

    /// In the order they are shown.
    public static let phone: [OloProduct] = [phoneStarterMonthly, phoneGrowthMonthly]
    public static var phoneIds: [String] { phone.map(\.id) }

    public static func phoneProduct(for id: String) -> OloProduct? { phone.first { $0.id == id } }
}

/// Moving between plans. Both plans of each app sit in one App Store subscription group, so buying the
/// other one is a change of plan, not a second subscription: Apple moves the person up at once (with a
/// prorated refund of what is left) or down at the next renewal.
public enum PlanChange: Equatable, Sendable {
    case current, upgrade, downgrade, subscribe

    static let rank: [String: Int] = ["free": 0, "starter": 1, "growth": 2, "enterprise": 3]

    /// How a plan of `productTier` relates to the person's plan now.
    public static func from(currentTier: String?, subscribed: Bool, to productTier: String) -> PlanChange {
        guard subscribed, let currentTier, let now = rank[currentTier], now > 0 else { return .subscribe }
        let target = rank[productTier] ?? 0
        if target == now { return .current }
        return target > now ? .upgrade : .downgrade
    }

    /// The button's words.
    public func label(planName: String) -> String {
        switch self {
        case .current: return "Current plan"
        case .upgrade: return "Upgrade to \(planName)"
        case .downgrade: return "Switch to \(planName)"
        case .subscribe: return "Subscribe"
        }
    }

    /// The line under the button saying when the change takes effect.
    public var when: String? {
        switch self {
        case .upgrade: return "Starts now. The App Store refunds what is left of your current plan."
        case .downgrade: return "Starts when your current plan renews."
        default: return nil
        }
    }

    /// Time to suggest moving up: under a tenth of the month's messages left on a paid plan below Growth.
    public static func shouldSuggestUpgrade(tier: String, subscribed: Bool, remaining: Int, limit: Int) -> Bool {
        guard subscribed, (rank[tier] ?? 0) == 1, limit > 0 else { return false }
        return Double(remaining) / Double(limit) < 0.1
    }
}
