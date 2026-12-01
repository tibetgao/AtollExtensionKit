import XCTest
@testable import CodexQuotaCore

final class DashboardFixtureTests: XCTestCase {
    func testSyntheticSnapshots() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let empty = try DashboardFixture.empty.snapshot(at: now)
        XCTAssertNil(empty.quota.shortWindow)
        XCTAssertNil(empty.quota.weeklyWindow)
        XCTAssertTrue(empty.threads.isEmpty)
        let populated = try DashboardFixture.populated.snapshot(at: now)
        XCTAssertEqual(populated.quota.shortWindow?.remainingPercent, 75)
        XCTAssertEqual(populated.quota.weeklyWindow?.remainingPercent, 20)
        XCTAssertEqual(populated.refreshedAt, now)
        XCTAssertEqual(Set(populated.threads.map(\.id)).count, 15)
    }

    func testBridgeRequiresCurrentCapabilityAndLoopbackAuthority() throws {
        let access = DashboardBridgeAccess(port: 9031)
        let other = DashboardBridgeAccess(port: 9031)
        let path = "/sessions?limit=5&token=" + access.credentials.token
        let valid = "GET \(path) HTTP/1.1\r\nHost: 127.0.0.1:9031\r\nOrigin: null"
        XCTAssertEqual(access.route(for: valid), path)
        XCTAssertNil(other.route(for: valid))
        XCTAssertNil(access.route(for: valid.replacingOccurrences(of: access.credentials.token, with: "")))
        XCTAssertNil(access.route(for: valid.replacingOccurrences(of: "127.0.0.1", with: "example.invalid")))
        XCTAssertNil(access.route(for: valid.replacingOccurrences(of: "Origin: null", with: "Origin: https://example.invalid")))
        XCTAssertNil(access.route(for: valid + "\r\nHost: 127.0.0.1:9031"))
    }
}
