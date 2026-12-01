import XCTest
@testable import CodexQuotaCore

final class CodexDashboardStateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPublicThreadFieldsNestedAgentSourceAndOldCacheRoundTrip() throws {
        let raw = #"{"id":"child","source":{"subAgent":{"thread_spawn":{"parent_thread_id":"parent","agent_nickname":"Verifier","agent_role":"reviewer","depth":1}}},"model":"configured-model","reasoningEffort":"high"}"#
        let thread = try JSONDecoder().decode(CodexThreadSummary.self, from: Data(raw.utf8))
        XCTAssertEqual(thread.parentThreadID, "parent")
        XCTAssertEqual(thread.sourceLabel, "Subagent")
        XCTAssertEqual(thread.displayName, "Verifier")
        XCTAssertEqual(thread.agentRole, "reviewer")
        XCTAssertEqual(thread.model, "configured-model")
        XCTAssertEqual(thread.reasoningEffort, "high")
        XCTAssertEqual(try JSONDecoder().decode(CodexThreadSummary.self, from: JSONEncoder().encode(thread)), thread)
        let fork = try JSONDecoder().decode(CodexThreadSummary.self, from: Data(#"{"id":"other","source":"cli","forkedFromId":"parent","name":"Saved job"}"#.utf8))
        XCTAssertNil(fork.parentThreadID)
        XCTAssertEqual(fork.displayName, "Saved job")
        XCTAssertEqual(fork.sourceLabel, "cli")
        let old = try JSONDecoder().decode(CodexThreadSummary.self, from: Data(#"{"id":"old","preview":"Earlier session"}"#.utf8))
        XCTAssertEqual(old.displayName, "Earlier session")
        XCTAssertNil(old.sourceLabel)
        XCTAssertNil(old.parentThreadID)
    }

    func testEarlyFailureOrCancellationCannotBecomeSuccessfulOnFinalEnvelope() throws {
        let cases: [([[String: Any]], CodexTaskActivity)] = [
            ([["type": "task_complete", "error": ["message": "fixture failure"]]], .failed),
            ([["type": "error"], ["type": "task_complete"]], .failed),
            ([["type": "turn_aborted"], ["type": "task_complete"]], .cancelled),
            ([["type": "stream_error"], ["type": "task_complete"]], .completed),
            ([["type": "task_complete", "error": NSNull()]], .completed),
            ([["type": "error","turn_id":"first"], ["type":"task_started","turn_id":"second"], ["type":"task_complete","turn_id":"second"]], .completed)
        ]
        for (events, expected) in cases {
            let obs = try observe([["type":"task_started","turn_id":"first"]] + events)
            XCTAssertEqual(obs.activity, expected)
            XCTAssertEqual(obs.details.turnCompletedAt != nil, expected == .completed)
            XCTAssertEqual(obs.details.turnFailedAt != nil, expected == .failed)
        }
    }

    func testSpeedDoesNotSpillAcrossTurns() throws {
        let token: (Int) -> [String: Any] = { count in
            ["type":"token_count","info":["total_token_usage":["output_tokens":count]]]
        }
        let before: [[String: Any]] = [["type":"task_started"],token(10),token(26),["type":"task_complete"]]
        XCTAssertEqual(try observe(before).details.outputTokensPerSecond, 16)
        XCTAssertNil(try observe(before + [["type":"task_started"]]).details.outputTokensPerSecond)
        XCTAssertEqual(try observe(before + [["type":"task_started"], token(31)]).details.outputTokensPerSecond, 5)
    }

    func testStaleOrRepeatedlyFailedQuotaRetainsHistoryAndSuccessTime() throws {
        let snapshot = try DashboardFixture.populated.snapshot(at: now)
        XCTAssertNotNil(snapshot.visibleQuota(at: now.addingTimeInterval(599)))
        XCTAssertNil(snapshot.visibleQuota(at: now.addingTimeInterval(600)))
        let failed = snapshot.markingQuotaRefreshFailed()
        XCTAssertNotNil(failed.visibleQuota(at: now))
        let unavailable = failed.markingQuotaRefreshFailed().updatingActivities([:])
        XCTAssertNil(unavailable.visibleQuota(at: now))
        XCTAssertEqual(unavailable.threads, snapshot.threads)
        XCTAssertEqual(unavailable.refreshedAt, snapshot.refreshedAt)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = CodexDashboardCache(fileURL: dir.appendingPathComponent("snapshot.json"))
        try cache.save(unavailable)
        XCTAssertNil(try XCTUnwrap(cache.load()).visibleQuota(at: now))
        try cache.save(snapshot)
        XCTAssertNotNil(try XCTUnwrap(cache.load()).visibleQuota(at: now))
    }

    func testWindowWithNoTimingFieldsAndExpiredPeer() throws {
        let raw = #"{"rateLimits":{"primary":{"usedPercent":99,"windowDurationMins":300,"resetsAt":1799999999},"secondary":{"usedPercent":10}}}"#
        let limits = try JSONDecoder().decode(CodexRateLimitsResult.self, from: Data(raw.utf8))
        let snapshot = CodexDashboardSnapshot(quota: .init(result: limits), threads: [], activities: [:], refreshedAt: now)
        let quota = try XCTUnwrap(snapshot.visibleQuota(at: now))
        XCTAssertNil(quota.shortWindow)
        let remaining = try XCTUnwrap(quota.weeklyWindow)
        XCTAssertEqual(remaining.remainingPercent, 90)
        XCTAssertNil(remaining.resetDate)
        XCTAssertEqual(quota.label(for: remaining), "Quota")
    }

    func testShowcaseParentageAndFailureRecency() throws {
        let sample = try DashboardFixture.showcase.snapshot(at: now)
        let parent = sample.threads[0], child = sample.threads[1]
        XCTAssertEqual(child.parentThreadID, parent.id)
        XCTAssertTrue(sample.isActiveSession(child, at: now))
        XCTAssertEqual(sample.details(for: child)?.outputTokensPerSecond, 18.5)
        let failure = sample.threads[2], cancelled = sample.threads[3], success = sample.threads[4]
        XCTAssertTrue(sample.isRecentFailure(failure, at: now))
        XCTAssertFalse(sample.isRecentFailure(failure, at: now.addingTimeInterval(112)))
        XCTAssertFalse(sample.isRecentFailure(cancelled, at: now))
        XCTAssertFalse(sample.isRecentCompletion(failure, at: now))
        XCTAssertTrue(sample.isRecentCompletion(success, at: now))
    }

    private func observe(_ events: [[String: Any]]) throws -> LocalCodexActivityMonitor.Observation {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let id = UUID().uuidString.lowercased()
        let thread = try JSONDecoder().decode(CodexThreadSummary.self, from: JSONEncoder().encode(["id": id]))
        let directory = root.appendingPathComponent(".codex/sessions/2026/12/02")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories:true)
        var bytes = Data()
        for (index, event) in events.enumerated() {
            bytes.append(try JSONSerialization.data(withJSONObject: [
                "timestamp": Int(now.timeIntervalSince1970) + index, "type":"event_msg", "payload":event
            ]))
            bytes.append(10)
        }
        try bytes.write(to:directory.appendingPathComponent("rollout-\(id).jsonl"))
        return try XCTUnwrap(LocalCodexActivityMonitor.observations(for: [thread], homeDirectory: root)[id])
    }
}
