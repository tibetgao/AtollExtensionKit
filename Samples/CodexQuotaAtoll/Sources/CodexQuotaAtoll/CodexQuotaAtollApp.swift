import CodexQuotaCore
import Darwin
import Foundation

@main
@MainActor
struct CodexQuotaAtollApp {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["--version"] { print("0.1.0-rc.2"); return }
        if arguments == ["--help"] { print(Options.usage); return }
        let options: Options
        do { options = try Options(arguments: arguments) }
        catch {
            FileHandle.standardError.write(Data((Options.usage + "\n").utf8))
            exit(64)
        }
        let liveClient = options.fixture == nil ? CodexAppServerClient() : nil
        let preferences = CodexDashboardPreferences(persistent: options.fixture == nil)
        let interactionServer = CodexInteractionServer(preferences: preferences, allowsActions: options.fixture == nil)
        let presenter = AtollQuotaPresenter(preferences: preferences, bridgeCredentials: interactionServer.access.credentials)
        var currentSnapshot: CodexDashboardSnapshot?

        do {
            guard presenter.isAtollInstalled else {
                throw AppError.atollNotInstalled
            }
            try await interactionServer.start()
            guard try await withTimeout(seconds: 15, operation: {
                try await presenter.requestAuthorization()
            }) else {
                throw AppError.authorizationDenied
            }
            if let fixture = options.fixture {
                let snapshot = try fixture.snapshot()
                interactionServer.update(snapshot: snapshot)
                try await withTimeout(seconds: 15) { try await presenter.show(snapshot) }
                printStatus(snapshot)
                while !options.once { try await Task.sleep(for: .seconds(60)) }
                await presenter.close()
                interactionServer.stop()
                return
            }

            guard let client = liveClient else { throw AppError.invalidArguments }
            await presenter.removeLegacyActivity()
            let cache = CodexDashboardCache()

            if let cached = cache.load() {
                currentSnapshot = cached
                interactionServer.update(snapshot: cached)
                try await withTimeout(seconds: 8) {
                    try await presenter.show(cached)
                }
                print("Codex dashboard: restored cached snapshot")
            }

            var nextFullRefresh = Date.distantPast
            repeat {
                let now = Date()
                if now >= nextFullRefresh {
                    nextFullRefresh = now.addingTimeInterval(options.interval)
                    do {
                        // Quota is intentionally fetched separately from the
                        // deeper session history. A slow historical page must
                        // never prevent the compact quota strip from updating.
                        let limits = try await withTimeout(seconds: 15) {
                            try await client.readRateLimits()
                        }
                        let threads: [CodexThreadSummary]
                        do {
                            threads = try await withTimeout(seconds: 40) {
                                try await client.listThreadHistory(maximumCount: 100)
                            }
                        } catch {
                            guard let cachedThreads = currentSnapshot?.threads,
                                  !cachedThreads.isEmpty else { throw error }
                            threads = cachedThreads
                            FileHandle.standardError.write(Data("Session history refresh failed; retaining \(cachedThreads.count) cached sessions: \(error.localizedDescription)\n".utf8))
                        }
                        let observations = await Task.detached {
                            LocalCodexActivityMonitor.observations(for: threads)
                        }.value
                        let dashboard = CodexDashboardSnapshot(
                            quota: CodexQuotaSnapshot(result: limits),
                            threads: threads,
                            activities: observations.mapValues(\.activity),
                            details: observations.mapValues(\.details)
                        )
                        currentSnapshot = dashboard
                        interactionServer.update(snapshot: dashboard)
                        try? cache.save(dashboard)
                        try await withTimeout(seconds: 15) {
                            try await presenter.show(dashboard)
                        }
                        printStatus(dashboard)
                    } catch {
                        FileHandle.standardError.write(Data("Refresh failed: \(error.localizedDescription)\n".utf8))
                        if let snapshot = currentSnapshot {
                            let degraded = degradedSnapshot(snapshot, for: error)
                            currentSnapshot = degraded
                            interactionServer.update(snapshot: degraded)
                            try? cache.save(degraded)
                            try? await presenter.show(degraded)
                        } else if options.once {
                            throw error
                        } else {
                            // Present the tab while leaving the last successful snapshot and cache empty.
                            let unavailable = CodexDashboardSnapshot.awaitingFirstRefresh
                            interactionServer.update(snapshot: unavailable)
                            do {
                                try await withTimeout(seconds: 15) { try await presenter.show(unavailable) }
                            } catch {
                                FileHandle.standardError.write(Data("Unable to publish the unavailable dashboard: \(error.localizedDescription)\n".utf8))
                            }
                        }
                    }
                }

                guard !options.once else { break }

                if let snapshot = currentSnapshot {
                    let liveThreads = snapshot.threads.filter {
                        switch snapshot.activity(for: $0) {
                        case .preparing, .running, .waitingForApproval, .waitingForInput, .reconnecting:
                            return true
                        default:
                            return false
                        }
                    }
                    let recentThreads = Array((liveThreads.isEmpty ? Array(snapshot.threads.prefix(1)) : liveThreads).prefix(5))
                    let recentObservations = await Task.detached {
                        LocalCodexActivityMonitor.observations(for: recentThreads)
                    }.value
                    var activities = snapshot.activities
                    activities.merge(recentObservations.mapValues(\.activity)) { _, latest in latest }
                    var details = snapshot.details ?? [:]
                    details.merge(recentObservations.mapValues(\.details)) { _, latest in latest }
                    if activities != snapshot.activities || details != snapshot.details {
                        let updated = snapshot.updatingMonitoring(activities: activities, details: details)
                        currentSnapshot = updated
                        interactionServer.update(snapshot: updated)
                        try? cache.save(updated)
                        try? await presenter.show(updated)
                        printStatus(updated)
                    }
                }

                do {
                    try await Task.sleep(for: .seconds(options.activityPollInterval))
                } catch is CancellationError {
                    break
                }
            } while true
        } catch {
            FileHandle.standardError.write(Data("codex-quota-atoll: \(error.localizedDescription)\n".utf8))
            await presenter.close()
            await liveClient?.stop()
            interactionServer.stop()
            exit(EXIT_FAILURE)
        }

        await presenter.close()
        await liveClient?.stop()
        interactionServer.stop()
    }

    private static func withTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let gate = ContinuationGate(continuation)
            Task {
                do {
                    await gate.resume(with: .success(try await operation()))
                } catch {
                    await gate.resume(with: .failure(error))
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                await gate.resume(with: .failure(AppError.timeout(seconds)))
            }
        }
    }

    private static func printStatus(_ dashboard: CodexDashboardSnapshot) {
        let snapshot = dashboard.quota
        let short = snapshot.shortWindow.map {
            "\(snapshot.label(for: $0)) \(Int($0.remainingPercent.rounded()))%"
        } ?? "primary n/a"
        let weekly = snapshot.weeklyWindow.map {
            "\(snapshot.label(for: $0)) \(Int($0.remainingPercent.rounded()))%"
        } ?? "secondary n/a"
        let credits = snapshot.credits?.balance.map { " credits \($0)" } ?? ""
        print("Codex dashboard: \(short), \(weekly)\(credits), \(dashboard.activity.rawValue)")
    }

    private static func degradedSnapshot(
        _ snapshot: CodexDashboardSnapshot,
        for error: Error
    ) -> CodexDashboardSnapshot {
        guard let latest = snapshot.latestThread,
              snapshot.activity.needsUserAction == false else { return snapshot }
        var activities = snapshot.activities
        if case AppError.timeout = error {
            activities[latest.id] = .timedOut
        } else {
            activities[latest.id] = .disconnected
        }
        return snapshot.updatingActivities(activities)
    }
}

private struct Options {
    static let usage = "Usage: codex-quota-atoll [--once] [--interval SECONDS (minimum 30)] [--fixture empty|populated]"
    var once = false
    var interval: TimeInterval = 300
    let activityPollInterval: TimeInterval = 2
    var fixture: DashboardFixture?

    init(arguments: [String]) throws {
        var arguments = arguments.makeIterator()
        while let flag = arguments.next() {
            switch flag {
            case "--once": once = true
            case "--interval":
                guard let text = arguments.next(), let value = TimeInterval(text), value.isFinite, value >= 30 else {
                    throw AppError.invalidArguments
                }
                interval = value
            case "--fixture":
                guard fixture == nil, let text = arguments.next(), let value = DashboardFixture(rawValue: text) else {
                    throw AppError.invalidArguments
                }
                fixture = value
            default: throw AppError.invalidArguments
            }
        }
    }
}

private enum AppError: LocalizedError {
    case invalidArguments
    case atollNotInstalled
    case authorizationDenied
    case timeout(TimeInterval)

    var errorDescription: String? {
        switch self {
        case .invalidArguments: return Options.usage
        case .atollNotInstalled:
            return "Atoll is not installed. Install and launch Atoll before running this companion."
        case .authorizationDenied:
            return "Atoll authorization was denied. Enable this app in Atoll Settings → Extensions."
        case .timeout(let seconds):
            return "The operation timed out after \(Int(seconds)) seconds. Ensure Atoll and Codex are running."
        }
    }
}

private actor ContinuationGate<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, Error>?

    init(_ continuation: CheckedContinuation<Value, Error>) {
        self.continuation = continuation
    }

    func resume(with result: Result<Value, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}
