import AppKit
import CodexQuotaCore
import Foundation
import Network

/// A loopback-only bridge used by Atoll's sandboxed web view.
///
/// Keeping navigation outside the HTML lets the dashboard remain fully local
/// while still using the public Codex deep-link surface.
final class CodexInteractionServer: @unchecked Sendable {
    static let port: NWEndpoint.Port = 9_031

    let access: DashboardBridgeAccess
    private let listeningPort: NWEndpoint.Port
    private let allowsActions: Bool
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.tibetgao.CodexQuotaAtoll.navigation")
    private let preferences: CodexDashboardPreferences
    private var snapshot: CodexDashboardSnapshot?

    init(preferences: CodexDashboardPreferences, allowsActions: Bool,
         port: NWEndpoint.Port = CodexInteractionServer.port) {
        self.listeningPort = port
        self.access = DashboardBridgeAccess(port: port.rawValue)
        self.allowsActions = allowsActions
        self.preferences = preferences
    }

    func start() async throws {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: listeningPort)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        self.listener = listener
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    ready.resume()
                case .failed(let error), .waiting(let error):
                    listener.stateUpdateHandler = nil
                    listener.cancel()
                    ready.resume(throwing: error)
                case .cancelled:
                    listener.stateUpdateHandler = nil
                    ready.resume(throwing: CancellationError())
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    func update(snapshot: CodexDashboardSnapshot) {
        queue.sync {
            self.snapshot = snapshot
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHeader(connection, buffered: Data())
    }

    private func receiveHeader(_ connection: NWConnection, buffered: Data) {
        let limit = 32_768
        connection.receive(minimumIncompleteLength: 1, maximumLength: limit - buffered.count) { [weak self] data, _, complete, error in
            guard let self, let data, !data.isEmpty, error == nil else { connection.cancel(); return }
            var buffer = buffered
            buffer.append(data)
            guard let end = buffer.range(of: Data([13, 10, 13, 10])) else {
                if complete || buffer.count == limit { connection.cancel() }
                else { self.receiveHeader(connection, buffered: buffer) }
                return
            }
            let header = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
            let response = self.access.route(for: header).flatMap(self.handle(target:)) ?? .notFound
            connection.send(content: response.encoded, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    private func handle(target: String) -> HTTPResponse? {
        guard let components = URLComponents(string: "http://127.0.0.1\(target)") else { return nil }
        if !allowsActions && !["/dashboard", "/dashboard.css", "/sessions", "/settings/display"].contains(components.path) { return nil }
        let destination: URL?
        switch components.path {
        case "/dashboard.css":
            return HTTPResponse(status: "200 OK", contentType: "text/css", body: Self.stylesheet)
        case "/dashboard":
            return dashboardResponse()
        case "/sessions":
            return sessionsResponse(components)
        case "/open/quota":
            // The desktop app does not expose a public Usage deep link. This
            // official web settings route opens the Usage and billing pane.
            destination = URL(string: "https://chatgpt.com/#settings/Usage")
        case "/open/thread":
            let id = components.queryItems?.first(where: { $0.name == "id" })?.value ?? ""
            guard Self.isValidThreadID(id) else { return nil }
            destination = URL(string: "codex://threads/\(id)")
        case "/answer":
            let id = components.queryItems?.first(where: { $0.name == "thread" })?.value ?? ""
            let value = components.queryItems?.first(where: { $0.name == "value" })?.value ?? ""
            guard Self.isValidThreadID(id), !value.isEmpty, value.count <= 500 else { return nil }
            DispatchQueue.main.async {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                if let url = URL(string: "codex://threads/\(id)") {
                    NSWorkspace.shared.open(url)
                }
            }
            return .noContent
        case "/settings/display":
            guard let name = components.queryItems?.first(where: { $0.name == "option" })?.value,
                  let option = CodexDisplayOption(rawValue: name),
                  let value = components.queryItems?.first(where: { $0.name == "value" })?.value,
                  value == "true" || value == "false" else { return nil }
            preferences.set(option, enabled: value == "true")
            return jsonResponse(preferences.displayOptions)
        case "/settings/accent":
            let value = components.queryItems?.first(where: { $0.name == "value" })?.value ?? ""
            guard let theme = CodexAccentTheme(rawValue: value) else { return nil }
            preferences.accentTheme = theme
            return .noContent
        case "/settings/font":
            let value = components.queryItems?.first(where: { $0.name == "value" })?.value ?? ""
            guard let size = CodexDashboardTextSize(rawValue: value) else { return nil }
            preferences.textSize = size
            return .noContent
        default:
            return nil
        }

        guard let destination else { return nil }
        DispatchQueue.main.async {
            NSWorkspace.shared.open(destination)
        }
        return .noContent
    }

    private func sessionsResponse(_ components: URLComponents) -> HTTPResponse {
        let query = components.queryItems ?? []
        let offset = max(0, Int(query.first(where: { $0.name == "offset" })?.value ?? "0") ?? 0)
        let limit = max(1, min(20, Int(query.first(where: { $0.name == "limit" })?.value ?? "5") ?? 5))
        guard let snapshot else {
            return jsonResponse(["items": [], "total": 0])
        }
        let threads = historyThreads(in: snapshot)
        let start = min(offset, threads.count)
        let end = min(start + limit, threads.count)
        let items = threads[start..<end].map {
            threadObject($0, snapshot: snapshot, includeDetails: true)
        }
        let object: [String: Any] = ["items": items, "total": threads.count]
        guard let body = try? JSONSerialization.data(withJSONObject: object) else {
            return .serverError
        }
        return HTTPResponse(status: "200 OK", contentType: "application/json", body: body)
    }

    private func historyThreads(in snapshot: CodexDashboardSnapshot) -> [CodexThreadSummary] {
        let now = Date()
        let completion = snapshot.threads.first { snapshot.isRecentCompletion($0, at: now) }?.id
        let failure = snapshot.threads.first { snapshot.isRecentFailure($0, at: now) }?.id
        return snapshot.threads.filter {
            !snapshot.isActiveSession($0) && $0.id != completion && $0.id != failure
        }
    }

    private func parentsFirst(_ threads: [CodexThreadSummary]) -> [CodexThreadSummary] {
        let byID = Dictionary(threads.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var visited = Set<String>()
        var result: [CodexThreadSummary] = []
        func append(_ thread: CodexThreadSummary) {
            guard visited.insert(thread.id).inserted else { return }
            if let parentID = thread.parentThreadID, let parent = byID[parentID] { append(parent) }
            result.append(thread)
        }
        for thread in threads { append(thread) }
        return result
    }

    private func dashboardResponse() -> HTTPResponse {
        guard let snapshot else {
            return jsonResponse(["active": [], "threadCount": 0])
        }
        let activeThreads = snapshot.threads.filter { snapshot.isActiveSession($0) }
        let quotaObject: (CodexRateLimitWindow?) -> [String: Any]? = { window in
            guard let window else { return nil }
            var object: [String: Any] = ["label": snapshot.quota.label(for: window), "remaining": window.remainingPercent]
            if let reset = window.resetsAt { object["resetsAt"] = reset }
            return object
        }
        var quota: [String: Any] = [:]
        let visible = snapshot.visibleQuota()
        if let primary = quotaObject(visible?.shortWindow) { quota["primary"] = primary }
        if let secondary = quotaObject(visible?.weeklyWindow) { quota["secondary"] = secondary }
        let active = parentsFirst(activeThreads).map { threadObject($0, snapshot: snapshot, includeDetails: true) }
        let completion = snapshot.threads.first(where: { snapshot.isRecentCompletion($0) })
            .map { threadObject($0, snapshot: snapshot, includeDetails: true) }
        let historyCount = historyThreads(in: snapshot).count
        var object: [String: Any] = [
            "quota": quota,
            "staleQuota": visible == nil && snapshot.refreshedAt != nil && snapshot.quota.headlineWindow != nil,
            "display": preferences.displayOptions,
            "navigationEnabled": allowsActions,
            "active": active,
            "threadCount": historyCount,
        ]
        if let refreshedAt = snapshot.refreshedAt {
            object["refreshedAt"] = Int64(refreshedAt.timeIntervalSince1970)
        }
        if let completion { object["completion"] = completion }
        if let failed = snapshot.threads.first(where: { snapshot.isRecentFailure($0) }) {
            object["failure"] = threadObject(failed, snapshot: snapshot, includeDetails: true)
        }
        return jsonResponse(object)
    }

    private func threadObject(
        _ thread: CodexThreadSummary,
        snapshot: CodexDashboardSnapshot,
        includeDetails: Bool
    ) -> [String: Any] {
        var item: [String: Any] = [
            "id": thread.id,
            "title": thread.displayName,
            "state": snapshot.activity(for: thread).rawValue,
            "updatedAt": thread.updatedAt,
        ]
        if let parent = thread.parentThreadID {
            item["parentID"] = parent
            item["parentTitle"] = snapshot.threads.first { $0.id == parent }?.displayName
        }
        item["source"] = thread.sourceLabel
        item["role"] = thread.agentRole
        item["model"] = thread.model
        item["effort"] = thread.reasoningEffort
        guard includeDetails, let details = snapshot.details(for: thread) else { return item }
        if let model = details.model { item["model"] = model }
        if let effort = details.reasoningEffort { item["effort"] = effort }
        if preferences.isEnabled(.showSpeed), let speed = details.outputTokensPerSecond { item["speed"] = speed }
        if let thinking = details.latestThinking { item["thinking"] = thinking }
        if let message = details.latestMessage { item["message"] = message }
        if let started = details.turnStartedAt { item["startedAt"] = Int64(started.timeIntervalSince1970) }
        if let completed = details.turnCompletedAt { item["completedAt"] = Int64(completed.timeIntervalSince1970) }
        if let duration = details.durationMilliseconds { item["durationMs"] = duration }
        item["plan"] = details.plan.map { ["text": $0.text, "status": $0.status] }
        if let question = details.question {
            item["question"] = [
                "title": question.title,
                "text": question.question,
                "options": question.options.map { ["label": $0.label, "detail": $0.detail ?? ""] },
            ]
        }
        return item
    }

    private func jsonResponse(_ object: [String: Any]) -> HTTPResponse {
        guard let body = try? JSONSerialization.data(withJSONObject: object) else { return .serverError }
        return HTTPResponse(status: "200 OK", contentType: "application/json", body: body)
    }

    private static func isValidThreadID(_ value: String) -> Bool {
        value.range(
            of: #"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"#,
            options: .regularExpression
        ) != nil
    }
}

private struct HTTPResponse {
    let status: String
    let contentType: String?
    let body: Data

    static let noContent = HTTPResponse(status: "204 No Content", contentType: nil, body: Data())
    static let notFound = HTTPResponse(status: "404 Not Found", contentType: nil, body: Data())
    static let serverError = HTTPResponse(status: "500 Internal Server Error", contentType: nil, body: Data())

    var encoded: Data {
        var headers = "HTTP/1.1 \(status)\r\nAccess-Control-Allow-Origin: null\r\nAccess-Control-Allow-Methods: GET\r\n"
        if let contentType {
            headers += "Content-Type: \(contentType); charset=utf-8\r\n"
        }
        headers += "Cache-Control: no-store\r\nConnection: close\r\nContent-Length: \(body.count)\r\n\r\n"
        var data = Data(headers.utf8)
        data.append(body)
        return data
    }
}
