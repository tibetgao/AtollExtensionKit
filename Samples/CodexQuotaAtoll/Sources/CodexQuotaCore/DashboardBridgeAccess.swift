import Foundation

/// A new listener publishes its capability only in the Atoll tab descriptor.
public struct DashboardBridgeAccess: Sendable {
    public let credentials = CodexDashboardBridgeCredentials()
    private let authority: String

    public init(port: UInt16) {
        authority = "127.0.0.1:\(port)"
    }

    public func route(for header: String) -> String? {
        let lines = header.components(separatedBy: "\r\n")
        let request = lines.first?.split(separator: " ") ?? []
        guard request.count == 3, request[0] == "GET", request[2] == "HTTP/1.1",
              request[1].hasPrefix("/"), !request[1].hasPrefix("//"),
              let target = URLComponents(string: String(request[1])), credentials.authorizes(target) else { return nil }
        var hosts: [String] = []
        var origins: [String] = []
        for line in lines.dropFirst() where !line.isEmpty {
            let fields = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard fields.count == 2 else { return nil }
            let value = fields[1].trimmingCharacters(in: .whitespaces)
            switch fields[0].lowercased() {
            case "host": hosts.append(value)
            case "origin": origins.append(value)
            default: break
            }
        }
        guard hosts == [authority], origins.isEmpty || origins == ["null"] else { return nil }
        return String(request[1])
    }
}
