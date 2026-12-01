import Foundation

/// Remaining quota for the two optional, compact usage surfaces.
public struct CodexUsageIndicatorState: Equatable, Sendable {
    public struct Reading: Equatable, Sendable {
        public let window: String
        public let percentRemaining: Int
        public let isUrgent: Bool
        public let limitReached: Bool

        public var text: String {
            limitReached ? "Limit reached" : "\(window) \(percentRemaining)%"
        }
    }

    public let menuTitle: String?
    public let menuDescription: String
    public let collapsed: Reading?

    public init(
        quota: CodexQuotaSnapshot?,
        menuBarEnabled: Bool,
        collapsedEnabled: Bool,
        deferToAlert: Bool,
        now: Date = Date()
    ) {
        let windows = [quota?.shortWindow, quota?.weeklyWindow].compactMap { $0 }.filter { window in
            window.usedPercent.isFinite && (window.resetDate.map { $0 > now } ?? true)
        }
        let tightest = windows.min { $0.remainingPercent < $1.remainingPercent }
        let reached = quota?.limitReached == true
        let urgent = reached || (tightest.map { $0.remainingPercent <= 20 } ?? false)
        let selected = urgent ? tightest : windows.first
        let reading = selected.flatMap { window in
            quota.map {
                Reading(window: $0.label(for: window),
                        percentRemaining: Int(window.remainingPercent.rounded()),
                        isUrgent: urgent, limitReached: reached)
            }
        }
        menuTitle = menuBarEnabled ? (reading?.text ?? "—") : nil
        if let quota, reading != nil {
            let details = windows.map { "\(quota.label(for: $0)): \(Int($0.remainingPercent.rounded()))% remaining" }
            menuDescription = (["Codex quota"] + (reached ? ["Limit reached"] : []) + details).joined(separator: "\n")
        } else {
            menuDescription = "Codex quota unavailable"
        }
        collapsed = collapsedEnabled && !deferToAlert ? reading : nil
    }
}
