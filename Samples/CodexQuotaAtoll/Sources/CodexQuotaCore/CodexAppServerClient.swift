import Darwin
import Foundation

public enum CodexAppServerError: LocalizedError {
    case notRunning
    case serverExited(Int32)
    case outputClosed
    case invalidMessage
    case rpc(code: Int?, message: String)

    public var errorDescription: String? {
        switch self {
        case .notRunning:
            return "codex app-server is not running"
        case .serverExited(let status):
            return "codex app-server exited with status \(status)"
        case .outputClosed:
            return "codex app-server closed its output"
        case .invalidMessage:
            return "codex app-server returned an invalid JSON-RPC message"
        case .rpc(let code, let message):
            return "codex app-server error\(code.map { " \($0)" } ?? ""): \(message)"
        }
    }
}

public actor CodexAppServerClient {
    private let executableURL: URL
    private let environment: [String: String]
    private var process: Process?
    private var input: FileHandle?
    private var readerTask: Task<Void, Never>?
    private var acceptsSubagentSourceFilter = true
    private var nextRequestID = 1
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]

    public init(
        executableURL: URL = URL(fileURLWithPath: "/usr/bin/env"),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.executableURL = executableURL
        self.environment = environment
    }

    deinit {
        readerTask?.cancel()
        if process?.isRunning == true { process?.terminate() }
    }

    public func start() async throws {
        guard process == nil else { return }

        let process = Process()
        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        if executableURL.path == "/usr/bin/env",
           let codexExecutable = Self.findCodexExecutable(in: environment) {
            process.executableURL = codexExecutable
            process.arguments = ["app-server"]
        } else {
            process.executableURL = executableURL
            process.arguments = ["codex", "app-server"]
        }
        process.environment = environment
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.standardError
        // A child can exit between isRunning and a write. Report EPIPE on this
        // descriptor without changing signal handling for the whole companion.
        guard fcntl(stdinPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        try process.run()

        self.process = process
        acceptsSubagentSourceFilter = true
        input = stdinPipe.fileHandleForWriting
        let output = stdoutPipe.fileHandleForReading
        readerTask = Task.detached { [weak self, weak process] in
            var buffer = Data()
            while !Task.isCancelled {
                let chunk = output.availableData
                guard !chunk.isEmpty else { break }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[..<newline]
                    buffer.removeSubrange(...newline)
                    await self?.handleMessage(Data(line))
                }
            }

            if let process { await self?.outputEnded(for: process) }
        }

        struct InitializeResult: Decodable {}
        do {
            let _: InitializeResult = try await request(
                method: "initialize",
                params: [
                    "clientInfo": [
                        "name": "codex_quota_atoll",
                        "title": "Codex Quota for Atoll",
                        "version": "0.1.0",
                    ],
                ]
            )
            guard self.process === process else { throw CodexAppServerError.notRunning }
            try sendNotification(method: "initialized")
        } catch {
            if self.process === process { closeSession(with: error) }
            throw error
        }
    }

    public func readRateLimits() async throws -> CodexRateLimitsResult {
        try await start()
        return try await request(method: "account/rateLimits/read")
    }

    public func listThreads(
        limit: Int = 6,
        cursor: String? = nil
    ) async throws -> CodexThreadListResult {
        try await start()
        var params: [String: Any] = [
            "limit": max(1, min(limit, 20)),
            "sortKey": "updated_at",
            "sortDirection": "desc",
            "archived": false,
        ]
        if let cursor, !cursor.isEmpty {
            params["cursor"] = cursor
        }
        // Without an explicit sourceKinds filter, Codex returns only interactive sources.
        if acceptsSubagentSourceFilter {
            params["sourceKinds"] = ["cli", "vscode", "exec", "appServer", "subAgentThreadSpawn"]
            do {
                return try await request(method: "thread/list", params: params)
            } catch CodexAppServerError.rpc(let code, _) where code == -32602 {
                params.removeValue(forKey: "sourceKinds")
                let legacy: CodexThreadListResult = try await request(method: "thread/list", params: params)
                acceptsSubagentSourceFilter = false
                return legacy
            }
        }
        return try await request(method: "thread/list", params: params)
    }

    /// Fetches a bounded history using the app-server's cursor pagination.
    /// The dashboard keeps this result in its disk cache, so opening Atoll never
    /// has to wait for older pages to arrive.
    public func listThreadHistory(
        maximumCount: Int = 100,
        pageSize: Int = 20
    ) async throws -> [CodexThreadSummary] {
        let maximumCount = max(1, min(maximumCount, 200))
        let pageSize = max(1, min(pageSize, 20))
        var cursor: String?
        var previousCursor: String?
        var threads: [CodexThreadSummary] = []
        var seen = Set<String>()

        while threads.count < maximumCount {
            let page = try await listThreads(limit: pageSize, cursor: cursor)
            for thread in page.data where seen.insert(thread.id).inserted {
                threads.append(thread)
                if threads.count == maximumCount { break }
            }

            previousCursor = cursor
            cursor = page.nextCursor
            guard !page.data.isEmpty,
                  let cursor,
                  !cursor.isEmpty,
                  cursor != previousCursor else { break }
        }

        return threads.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func stop() {
        closeSession(with: CodexAppServerError.notRunning)
    }

    private func closeSession(with error: Error) {
        readerTask?.cancel()
        readerTask = nil
        input?.closeFile()
        input = nil
        if process?.isRunning == true {
            process?.terminate()
        }
        process = nil
        failPending(with: error)
    }

    private func request<Result: Decodable>(
        method: String,
        params: [String: Any]? = nil
    ) async throws -> Result {
        guard process?.isRunning == true, let input else {
            throw CodexAppServerError.notRunning
        }

        let id = nextRequestID
        nextRequestID += 1
        var message: [String: Any] = ["method": method, "id": id]
        if let params { message["params"] = params }
        let payload = try Self.encodedLine(message)

        let resultData = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Data, Error>) in
            pending[id] = continuation
            do {
                try input.write(contentsOf: payload)
            } catch {
                pending.removeValue(forKey: id)
                continuation.resume(throwing: error)
            }
        }
        return try JSONDecoder().decode(Result.self, from: resultData)
    }

    private func sendNotification(method: String) throws {
        guard let input else { throw CodexAppServerError.notRunning }
        try input.write(contentsOf: Self.encodedLine(["method": method]))
    }

    private func handleMessage(_ data: Data) {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let id = object["id"] as? Int,
            let continuation = pending.removeValue(forKey: id)
        else { return }

        if let error = object["error"] as? [String: Any] {
            continuation.resume(throwing: CodexAppServerError.rpc(
                code: error["code"] as? Int,
                message: error["message"] as? String ?? "Unknown error"
            ))
            return
        }

        guard let result = object["result"],
              let resultData = try? JSONSerialization.data(withJSONObject: result)
        else {
            continuation.resume(throwing: CodexAppServerError.invalidMessage)
            return
        }
        continuation.resume(returning: resultData)
    }

    private func outputEnded(for source: Process) {
        guard process === source else { return }
        // EOF can precede termination or come from a child that stays alive.
        // Foundation raises an Objective-C exception for terminationStatus until exit.
        let error: CodexAppServerError = source.isRunning ? .outputClosed : .serverExited(source.terminationStatus)
        closeSession(with: error)
    }

    private func failPending(with error: Error) {
        let continuations = pending.values
        pending.removeAll()
        continuations.forEach { $0.resume(throwing: error) }
    }

    private static func encodedLine(_ object: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(0x0A)
        return data
    }

    private static func findCodexExecutable(in environment: [String: String]) -> URL? {
        let fileManager = FileManager.default
        if let override = environment["CODEX_EXECUTABLE"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        var candidates: [String] = []
        if let path = environment["PATH"] {
            candidates.append(contentsOf: path.split(separator: ":").map {
                URL(fileURLWithPath: String($0)).appendingPathComponent("codex").path
            })
        }
        candidates.append(contentsOf: [
            "/Applications/ChatGPT.app/Contents/Resources/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/codex").path,
        ])

        return candidates.lazy
            .filter { fileManager.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
            .first
    }
}
