import Foundation

public struct CodexDashboardCache: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CodexQuotaAtoll/dashboard-snapshot.json")
    }

    public func load() -> CodexDashboardSnapshot? {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(CodexDashboardSnapshot.self, from: data),
              snapshot.refreshedAt != nil else { return nil }
        return snapshot
    }

    public func save(_ snapshot: CodexDashboardSnapshot) throws {
        guard snapshot.refreshedAt != nil else { return }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
    }
}
