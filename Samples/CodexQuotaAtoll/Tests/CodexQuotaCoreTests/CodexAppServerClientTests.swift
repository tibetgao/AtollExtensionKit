import Foundation
import XCTest
@testable import CodexQuotaCore

final class CodexAppServerClientTests: XCTestCase {
    private var directory: URL!
    private var executable: URL { directory.appendingPathComponent("synthetic-codex") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func install(_ script: String) throws {
        try ("#!/bin/sh\n" + script + "\n").write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
    }

    private func client() -> CodexAppServerClient {
        CodexAppServerClient(environment: ["PATH": "/usr/bin:/bin", "CODEX_EXECUTABLE": executable.path])
    }

    private let servingScript = #"""
    [ "$1" = app-server ] || exit 64
    while IFS= read -r line; do
        case "$line" in
            *'"method":"initialized"'*) continue ;;
            *'"method":"initialize"'*) result='{}' ;;
            *'rateLimits'*) result='{"rateLimits":{"primary":{"usedPercent":25,"windowDurationMins":300,"resetsAt":2000000000}}}' ;;
            *'thread'*) result='{"data":[]}' ;;
            *) exit 65 ;;
        esac
        id=$(printf '%s\n' "$line" | sed -E 's/.*"id":([0-9]+).*/\1/')
        printf '{"id":%s,"result":%s}\n' "$id" "$result"
    done
    """#

    func testMissingExplicitExecutableFailsWithoutFallingBack() async throws {
        let client = client()
        do {
            try await client.start()
            XCTFail("A missing explicit executable should fail to launch")
        } catch {
            XCTAssertEqual((error as NSError).domain, NSCocoaErrorDomain)
        }
        await client.stop()
    }

    func testImmediateExitDoesNotCrashCompanion() async throws {
        try install("exit 65")
        let client = client()
        do {
            try await client.start()
            XCTFail("An exited server cannot complete initialization")
        } catch {
            // EOF, EPIPE and process-exited errors can race.
        }
        await client.stop()
    }

    func testClosingStdoutWhileRunningFailsPendingRequestAndAllowsRestart() async throws {
        try install("IFS= read -r request\nexec 1>&-\nexec /bin/sleep 30")
        let client = client()
        do {
            try await client.start()
            XCTFail("A server that closed stdout cannot reply")
        } catch CodexAppServerError.outputClosed {
            // The process was still alive after closing stdout.
        }

        try install(servingScript)
        let limits = try await client.readRateLimits()
        XCTAssertEqual(limits.rateLimits.primary?.remainingPercent, 75)
        let threads = try await client.listThreads()
        XCTAssertTrue(threads.data.isEmpty)
        await client.stop()
    }
}
