#!/usr/bin/env swift
import Foundation
import Darwin

// Release-specific checks. These are SHA-256 hashes of the executable inside
// each published asset, not hashes of its ZIP or DMG.
let hostSHA = "ccb5ba64b86c612212f9cc7dda6c0c109c1e178a12a836dd9e3745dafb258baa"
let rc3SHA = "e97a87d9439e966e333226fa1ac14c8fb0430af6c0b4a4699d3713060571123f"
let pluginID = "com.tibetgao.CodexQuotaAtoll"
let hostRequirement = #"anchor apple generic and certificate leaf[subject.OU] = "9Y64TRM77N" and identifier "com.Ebullioscopic.Atoll""#
struct CheckError: Error { let message: String; init(_ message: String) { self.message = message } }
func check(_ ok: Bool, _ message: String) throws { if !ok { throw CheckError(message) } }
func run(_ path: String, _ args: [String], includeStderr: Bool = false) -> (Int32, String) {
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = args
    task.standardOutput = pipe
    task.standardError = includeStderr ? pipe : FileHandle.nullDevice
    do { try task.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return (task.terminationStatus, String(decoding: data, as: UTF8.self))
}
func emit(_ row: [String: Any]) throws {
    let data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes])
    print(String(decoding: data, as: UTF8.self))
    fflush(stdout)
}
func listener(_ port: Int) throws -> Int32 {
    let result = run("/usr/sbin/lsof", ["-nP", "-a", "-u\(getuid())", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fpn"])
    let fields = result.1.split(separator: "\n")
    let pids = Set(fields.filter { $0.first == "p" }.compactMap { Int32($0.dropFirst()) })
    let endpoints = fields.filter { $0.first == "n" }.map { String($0.dropFirst()) }
    guard result.0 == 0, pids.count == 1, let pid = pids.first, !endpoints.isEmpty,
          endpoints.allSatisfy({ ["127.0.0.1:\(port)", "[::1]:\(port)"].contains($0) }) else {
        throw CheckError("Expected one current-user loopback listener on port \(port)")
    }
    return pid
}
func executable(_ pid: Int32) throws -> URL {
    var buffer = [CChar](repeating: 0, count: 4096)
    let count = buffer.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
    guard count > 0 else { throw CheckError("Unable to identify process executable") }
    return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath()
}
func hasHash(_ binary: URL, _ expected: String) -> Bool {
    let result = run("/usr/bin/shasum", ["-a", "256", binary.path])
    return result.0 == 0 && result.1.split(separator: " ").first == Substring(expected)
}
func codeHash(_ pathOrPID: String, arch: String? = nil) -> String? {
    var args = ["--display", "--verbose=4"]
    if let arch { args += ["--arch", arch] }
    let result = run("/usr/bin/codesign", args + [pathOrPID], includeStderr: true)
    guard result.0 == 0 else { return nil }
    return result.1.split(separator: "\n").first { $0.hasPrefix("CDHash=") }.map { String($0.dropFirst(7)) }
}
func runningImageMatchesDisk(_ pid: Int32, _ url: URL, archs: [String]) -> Bool {
    guard let live = codeHash("+\(pid)") else { return false }
    return archs.contains(where: { codeHash(url.path, arch: $0) == live })
}
func agentPID() throws -> Int32 {
    // Target a single service. Never print launchd output or its environment.
    let result = run("/bin/launchctl", ["list", pluginID])
    for line in result.1.split(separator: "\n") {
        let words = line.split(whereSeparator: { $0.isWhitespace })
        if result.0 == 0, words.count == 3, words[0] == "\"PID\"", words[1] == "=",
           let pid = Int32(words[2].trimmingCharacters(in: CharacterSet(charactersIn: ";"))) { return pid }
    }
    throw CheckError("The installed companion LaunchAgent has no visible running PID")
}
func identifyHost() throws -> Int32 {
    let host = try listener(9020), hostExe = try executable(host)
    let bundleURL = hostExe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    try check(Bundle(url: bundleURL)?.executableURL?.resolvingSymlinksInPath() == hostExe,
              "Port 9020 is not owned by the expected application bundle")
    try check(Bundle(url: bundleURL)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == "3.1.0"
              && hasHash(hostExe, hostSHA), "Port 9020 is not the pinned Atoll 3.1.0 release")
    try check(run("/usr/bin/codesign", ["--verify", "--strict", "-R="+hostRequirement, bundleURL.path]).0 == 0,
              "Atoll bundle failed the publisher signature check")
    try check(run("/usr/bin/codesign", ["--verify", "+\(host)"]).0 == 0,
              "Atoll's running process failed dynamic signature verification")
    try check(runningImageMatchesDisk(host, hostExe, archs: ["arm64","x86_64"]),
              "Atoll's loaded code directory does not match the verified release executable")
    return host
}
func identifyCompanion(expectedSHA: String) throws -> Int32 {
    let companion = try listener(9031), companionExe = try executable(companion)
    let expectedCompanion = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/CodexQuotaAtoll/codex-quota-atoll").resolvingSymlinksInPath()
    let service = try agentPID()
    try check(service == companion && companionExe == expectedCompanion, "Port 9031 does not belong to the installed companion job")
    try check(hasHash(companionExe, expectedSHA) && run("/usr/bin/codesign", ["--verify", "+\(companion)"]).0 == 0
              && runningImageMatchesDisk(companion, companionExe, archs: ["arm64"]),
              "Companion does not match the expected release executable")
    return companion
}

// Project the matching extension receipt only. Never output arbitrary metadata or web content.
struct Receipt: Equatable {
    let receivedAt: Date
    let companionVersion: String?

    func checkVersion(_ expected: String) throws {
        if let companionVersion {
            try check(companionVersion == expected, "Host descriptor version differs from the expected companion release")
        } else {
            try check(["0.1.0-preview.1", "0.1.0-rc.1", "0.1.0-rc.2"].contains(expected),
                      "Host descriptor is missing the expected companion version")
        }
    }
}

struct Row: Decodable {
    enum Keys: CodingKey { case bundleIdentifier, descriptor, receivedAt }
    struct Descriptor: Decodable {
        struct Tab: Decodable { let title, contentLayout: String?; let allowWebInteraction: Bool? }
        struct Metadata: Decodable { let companionVersion: String? }
        let bundleIdentifier, id: String
        let tab: Tab?
        let metadata: Metadata?
    }
    let receipt: Receipt?
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        guard try fields.decode(String.self, forKey: .bundleIdentifier) == pluginID else { receipt = nil; return }
        let d = try fields.decode(Descriptor.self, forKey: .descriptor)
        guard d.bundleIdentifier == pluginID, d.id == "codex-dashboard" else { receipt = nil; return }
        try check(d.tab?.title == "Codex" && d.tab?.contentLayout == "contentOnly" && d.tab?.allowWebInteraction == true,
                  "The matching dashboard has unexpected layout or interaction settings")
        receipt = Receipt(receivedAt: try fields.decode(Date.self, forKey: .receivedAt),
                          companionVersion: d.metadata?.companionVersion)
    }
}

func receipt(_ data: Data) throws -> Receipt? {
    let matches = try JSONDecoder().decode([Row].self, from: data).compactMap(\.receipt)
    try check(matches.count <= 1, "Multiple matching descriptors")
    return matches.first
}

func persisted(_ url: URL) throws -> Receipt? {
    do { return try receipt(Data(contentsOf: url)) }
    catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
}

func fresh(old: Receipt?, disk: Receipt?, broadcast: Receipt?, start: Date) -> Bool {
    guard let disk else { return false }
    return disk.receivedAt != old?.receivedAt && disk.receivedAt >= start && disk == broadcast
}

func selfTest() throws {
    let legacy = #"[{"bundleIdentifier":"com.tibetgao.CodexQuotaAtoll","descriptor":{"id":"codex-dashboard","bundleIdentifier":"com.tibetgao.CodexQuotaAtoll","tab":{"title":"Codex","contentLayout":"contentOnly","allowWebInteraction":true,"webContent":{"html":"synthetic ignored content"}}},"receivedAt":25},{"bundleIdentifier":"test.other","descriptor":42}]"#
    let version = "0.1.0-rc.3"
    let metadata = #""metadata":{"companionVersion":"0.1.0-rc.3","other":{"ignored":true}},"tab":"#
    let current = legacy.replacingOccurrences(of: #""tab":"#, with: metadata)
    guard let old = try receipt(Data(legacy.utf8)), let new = try receipt(Data(current.utf8)) else {
        throw CheckError("Missing synthetic receipt")
    }
    let time = Date(timeIntervalSinceReferenceDate: 25)
    try check(old == Receipt(receivedAt: time, companionVersion: nil)
              && new == Receipt(receivedAt: time, companionVersion: version), "Fixture projection failed")
    try old.checkVersion("0.1.0-rc.2")
    try new.checkVersion(version)
    try check((try? old.checkVersion(version)) == nil && (try? new.checkVersion("0.1.0-rc.2")) == nil,
              "Missing or mismatched version accepted")
    try check(try receipt(Data("[]".utf8)) == nil, "Empty fixture failed")
    do {
        _ = try receipt(Data(current.replacingOccurrences(of: "contentOnly", with: "standard").utf8))
        throw CheckError("Invalid fixture accepted")
    } catch let e as CheckError where e.message == "The matching dashboard has unexpected layout or interaction settings" {}
    let start = time.addingTimeInterval(-1)
    try check(fresh(old: nil, disk: new, broadcast: new, start: start)
              && !fresh(old: old, disk: new, broadcast: new, start: start)
              && !fresh(old: nil, disk: new, broadcast: old, start: start)
              && !fresh(old: nil, disk: new, broadcast: nil, start: start)
              && !fresh(old: nil, disk: new, broadcast: new, start: time.addingTimeInterval(1)), "Freshness fixture failed")
    try emit(["selfTest": "passed"])
}

func observe(_ seconds: Int?, version: String, sha: String) throws {
    let host = try identifyHost()
    let snapshot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/AtollExtensions/notch_experiences.json")
    let center = DistributedNotificationCenter.default()
    var broadcast: Receipt?
    let started = Date()
    let token = center.addObserver(forName: .init("com.ebullioscopic.Atoll.extensions.notchExperienceSnapshot"),
                                   object: nil, queue: .main) { note in
        guard (note.userInfo?["sourcePID"] as? NSNumber)?.int32Value == host,
              let data = note.userInfo?["payloads"] as? Data else { return }
        broadcast = try? receipt(data)
    }
    defer { center.removeObserver(token) }
    let baseline = try persisted(snapshot)
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var summary: [String:Any] = ["hostPID":host, "hostExecutable":"Atoll.app/Contents/MacOS/Atoll", "hostVersion":"3.1.0",
                                  "descriptorPresent":baseline != nil, "observationStartUTC":iso.string(from: started)]
    if let baseline { summary["receivedUTC"] = iso.string(from: baseline.receivedAt) }
    func reportCompanion(receipt: Receipt?) throws {
        try receipt?.checkVersion(version)
        summary["companionPID"] = try identifyCompanion(expectedSHA: sha)
        summary["companionExecutable"] = "~/Library/Application Support/CodexQuotaAtoll/codex-quota-atoll"
        summary["companionVersion"] = version
        summary["companionSHA256"] = sha
        if let receipt {
            if let verifiedVersion = receipt.companionVersion { summary["descriptorCompanionVersion"] = verifiedVersion }
            summary["bundleID"] = pluginID
            summary["experienceID"] = "codex-dashboard"
            summary["tab"] = "Codex"
            summary["contentLayout"] = "contentOnly"
        }
        try check(try listener(9020) == host, "Host changed during observation")
        try emit(summary)
    }
    guard let seconds else {
        try reportCompanion(receipt: baseline)
        try check(baseline != nil, "The matching persisted descriptor was not found")
        return
    }
    try emit(summary)
    let deadline = ProcessInfo.processInfo.systemUptime + Double(seconds)
    while ProcessInfo.processInfo.systemUptime < deadline {
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.25))
        if let broadcast, let disk = try persisted(snapshot), fresh(old: baseline, disk: disk, broadcast: broadcast, start: started) {
            try check(try identifyHost() == host, "Host changed during observation")
            summary["descriptorPresent"] = true
            summary["newRegistrationObserved"] = true
            summary["receivedUTC"] = iso.string(from: disk.receivedAt)
            try reportCompanion(receipt: disk)
            return
        }
    }
    throw CheckError("No new matching registration observed during the interval")
}

do {
    var args = Array(CommandLine.arguments.dropFirst())
    var version = "0.1.0-rc.3", sha = rc3SHA
    if args.count >= 3 && args[args.count - 3] == "--expect-companion" {
        version = args[args.count - 2]
        sha = args[args.count - 1].lowercased()
        try check(version.range(of: #"^[0-9][A-Za-z0-9.+-]{0,63}$"#, options: .regularExpression) != nil &&
                  sha.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil,
                  "Expected a release version and a 64-digit executable SHA-256")
        args.removeLast(3)
    }
    if args == ["--self-test"] { try selfTest() }
    else if args == ["host"] { try emit(["hostPID":identifyHost(), "hostVersion":"3.1.0", "hostSHA256":hostSHA]) }
    else if args == ["status"] { try observe(nil, version: version, sha: sha) }
    else if args.count == 2, args[0] == "wait-new", let seconds = Int(args[1]), (1...600).contains(seconds) {
        try observe(seconds, version: version, sha: sha)
    } else { throw CheckError("Usage: swift verify-running-companion.swift host | status | wait-new SECONDS [--expect-companion VERSION SHA256] | --self-test") }
} catch {
    let message = (error as? CheckError)?.message ?? "Unable to decode the expected host snapshot"
    FileHandle.standardError.write(Data((message + "\n").utf8)); exit(1)
}
