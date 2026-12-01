import Foundation

/// In-memory data for checking a real Atoll installation without an account.
public enum DashboardFixture: String {
    case empty, populated, showcase

    public func snapshot(at now: Date = Date()) throws -> CodexDashboardSnapshot {
        let timestamp = Int64(now.timeIntervalSince1970)
        var limits: [String: Any] = [:]
        var threads: [CodexThreadSummary] = []
        if self != .empty {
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
        if self == .showcase {
            let titles = ["Review release", "Check installation", "Package build failed", "Cancelled experiment", "Verified release"]
            let states: [CodexTaskActivity] = [.running, .running, .failed, .cancelled, .completed]
            let parentID = "00000000-0000-4000-8000-000000000101"
            var activities: [String: CodexTaskActivity] = [:]
            var details: [String: CodexSessionDetails] = [:]
            threads = titles.enumerated().map { offset, title in
                let id = String(format: "00000000-0000-4000-8000-%012d", 101 + offset)
                let state = states[offset]
                let failedAt = state == .failed ? now.addingTimeInterval(-8) : nil
                let completedAt = state == .completed ? now.addingTimeInterval(-20) : nil
                activities[id] = state
                details[id] = CodexSessionDetails(
                    model: "example-model", reasoningEffort: "high",
                    outputTokensPerSecond: state == .running ? 18.5 : nil,
                    latestMessage: title, turnStartedAt: now.addingTimeInterval(-90),
                    turnCompletedAt: completedAt, turnFailedAt: failedAt
                )
                return CodexThreadSummary(
                    id: id, name: title, preview: title, cwd: "/example",
                    status: state == .running ? .active(waitingOnApproval: false, waitingOnUserInput: false) : .notLoaded,
                    modelProvider: "example", createdAt: timestamp - 180,
                    updatedAt: Int64((failedAt ?? completedAt ?? now).timeIntervalSince1970),
                    parentThreadID: offset == 1 ? parentID : nil, sourceLabel: offset == 1 ? "Subagent" : "cli",
                    agentNickname: offset == 1 ? "Verifier" : nil, agentRole: offset == 1 ? "reviewer" : nil
                )
            }
            return CodexDashboardSnapshot(quota: .init(result: result), threads: threads, activities: activities,
                                          details: details, refreshedAt: now)
        }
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
