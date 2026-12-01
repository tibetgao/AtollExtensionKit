import Foundation

/// In-memory data for checking a real Atoll installation without an account.
public enum DashboardFixture: String {
    case empty, populated

    public func snapshot(at now: Date = Date()) throws -> CodexDashboardSnapshot {
        let timestamp = Int64(now.timeIntervalSince1970)
        var limits: [String: Any] = [:]
        var threads: [CodexThreadSummary] = []
        if self == .populated {
            limits = [
                "primary": ["usedPercent": 25, "windowDurationMins": 300, "resetsAt": timestamp + 3600],
                "secondary": ["usedPercent": 80, "windowDurationMins": 10080, "resetsAt": timestamp + 86400]
            ]
            threads = (1...15).map { index in
                CodexThreadSummary(
                    id: String(format: "00000000-0000-4000-8000-%012d", index),
                    name: "Example session \(index)", preview: "", cwd: "/example",
                    status: .idle, modelProvider: "example",
                    createdAt: timestamp - Int64(60 * index), updatedAt: timestamp - Int64(index)
                )
            }
        }
        let data = try JSONSerialization.data(withJSONObject: ["rateLimits": limits])
        let result = try JSONDecoder().decode(CodexRateLimitsResult.self, from: data)
        let details = Dictionary(uniqueKeysWithValues: threads.map { thread in
            (thread.id, CodexSessionDetails(
                model: "example-model", reasoningEffort: "medium",
                latestMessage: "Synthetic session preview for the Atoll dashboard."
            ))
        })
        return CodexDashboardSnapshot(
            quota: .init(result: result), threads: threads, activities: [:], details: details, refreshedAt: now
        )
    }
}
