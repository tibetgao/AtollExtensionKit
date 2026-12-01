import CodexQuotaCore
import Darwin
import Foundation

@main
@MainActor
struct CodexQuotaAtollApp {
    static let releaseVersion = "0.1.0-rc.4"

    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments == ["--version"] { print(releaseVersion); return }
        if arguments == ["--help"] { print(Options.usage); return }
        let options: Options
        do { options = try Options(arguments: arguments) }
        catch {
            FileHandle.standardError.write(Data((Options.usage + "\n").utf8))
            exit(64)
        }
        let liveClient = options.fixture == nil ? CodexAppServerClient() : nil
        let preferences = CodexDashboardPreferences(persistent: options.fixture == nil)
        for setting in options.fixtureOptions { preferences.set(setting, enabled: true) }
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
                while !options.once {
                    try await Task.sleep(for: .seconds(options.activityPollInterval))
                    await presenter.maintain(snapshot)
                }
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
                    let dashboard: CodexDashboardSnapshot
                    do {
                        let limits = try await withTimeout(seconds: 15) {
                            try await client.readRateLimits()
                        }
                        let threads: [CodexThreadSummary]
                        do {
                            threads = try await withTimeout(seconds: 40) {
                                try await client.listThreadHistory(maximumCount: 100)
                            }
                        } catch {
                            threads = currentSnapshot?.threads ?? []
                            FileHandle.standardError.write(Data("Session history refresh failed; retaining \(threads.count) cached sessions: \(error.localizedDescription)\n".utf8))
                        }
                        let observations = await Task.detached {
                            LocalCodexActivityMonitor.observations(for: threads)
                        }.value
                        dashboard = CodexDashboardSnapshot(
                            quota: CodexQuotaSnapshot(result: limits),
                            threads: threads,
                            activities: observations.mapValues(\.activity),
                            details: observations.mapValues(\.details)
                        )
                        currentSnapshot = dashboard
                        try? cache.save(dashboard)
                    } catch {
                        FileHandle.standardError.write(Data("Quota refresh failed: \(error.localizedDescription)\n".utf8))
                        if let snapshot = currentSnapshot {
                            dashboard = snapshot.markingQuotaRefreshFailed()
                            currentSnapshot = dashboard
                            try? cache.save(dashboard)
                        } else {
                            dashboard = .awaitingFirstRefresh
                        }
                        if options.once { throw error }
                    }

                    interactionServer.update(snapshot: dashboard)
                    do {
                        try await withTimeout(seconds: 15) { try await presenter.show(dashboard) }
                    } catch {
                        if options.once { throw error }
                        FileHandle.standardError.write(Data("Host publication failed: \(error.localizedDescription)\n".utf8))
                    }
                    printStatus(dashboard)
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

                await presenter.maintain(currentSnapshot ?? .awaitingFirstRefresh)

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


}

private struct Options {
    static let usage = "Usage: codex-quota-atoll [--once] [--interval SECONDS (minimum 30)] [--fixture empty|populated|showcase] [--fixture-option DISPLAY_OPTION]"
    var once = false
    var interval: TimeInterval = 300
    let activityPollInterval: TimeInterval = 2
    var fixture: DashboardFixture?
    var fixtureOptions: [CodexDisplayOption] = []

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
            case "--fixture-option":
                guard let text = arguments.next(), let option = CodexDisplayOption(rawValue: text) else {
                    throw AppError.invalidArguments
                }
                fixtureOptions.append(option)
            case "--fixture":
                guard fixture == nil, let text = arguments.next(), let value = DashboardFixture(rawValue: text) else {
                    throw AppError.invalidArguments
                }
                fixture = value
            default: throw AppError.invalidArguments
            }
        }
        guard fixture != nil || fixtureOptions.isEmpty else { throw AppError.invalidArguments }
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
