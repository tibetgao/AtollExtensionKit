import Foundation
import XCTest
@testable import CodexQuotaCore

final class CodexUsageIndicatorTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    private func state(shortUsed: Double? = 20, weekUsed: Double? = 30, shortDuration: Int? = 300, shortReset: Int64? = 1_900_010_000,
                       weekReset: Int64 = 1_900_110_000, reached: Bool = false, menu: Bool = true,
                       collapsed: Bool = true, alert: Bool = false) -> CodexUsageIndicatorState {
        let limits = CodexRateLimits(
            primary: shortUsed.map { CodexRateLimitWindow(usedPercent: $0, windowDurationMins: shortDuration, resetsAt: shortReset) },
            secondary: weekUsed.map { CodexRateLimitWindow(usedPercent: $0, windowDurationMins: 10_080, resetsAt: weekReset) },
            credits: nil, planType: nil, rateLimitReachedType: nil, spendControlReached: reached)
        return CodexUsageIndicatorState(quota: CodexQuotaSnapshot(result: .init(rateLimits: limits)),
                                        menuBarEnabled: menu, collapsedEnabled: collapsed, deferToAlert: alert, now: now)
    }

    func testNormallyShowsShortWindowAndExplainsBoth() {
        let result = state()
        XCTAssertEqual(result.menuTitle, "5h 80%")
        XCTAssertEqual(result.collapsed?.isUrgent, false)
        XCTAssertTrue(result.menuDescription.contains("Week: 70% remaining"))
    }

    func testTightestWindowTakesPriorityAtInclusiveThreshold() {
        XCTAssertEqual(state(weekUsed: 79).menuTitle, "5h 80%")
        let atThreshold = state(weekUsed: 80)
        XCTAssertEqual(atThreshold.menuTitle, "Week 20%")
        XCTAssertEqual(atThreshold.collapsed?.isUrgent, true)
        XCTAssertEqual(state(shortUsed: 99, weekUsed: 93).menuTitle, "5h 1%")
        XCTAssertEqual(state(shortUsed: 80, weekUsed: 100).menuTitle, "Week 0%")
    }

    func testUnavailableOrExpiredWindowsClearOldNumbers() {
        let missing = CodexUsageIndicatorState(quota: nil, menuBarEnabled: true, collapsedEnabled: true, deferToAlert: false, now: now)
        XCTAssertEqual(missing.menuTitle, "—")
        XCTAssertNil(missing.collapsed)
        XCTAssertEqual(state(shortReset: 1_900_000_000).menuTitle, "Week 70%")
        XCTAssertEqual(state(shortUsed: nil, weekUsed: nil), missing)
        XCTAssertEqual(state(shortReset: 1_900_000_000, weekReset: 1_899_999_999), missing)
        XCTAssertEqual(state(shortUsed: .nan, weekUsed: nil), missing)
    }

    func testPreferencesAndAlertPrecedenceAreIndependent() {
        XCTAssertNil(state(menu: false, collapsed: false).menuTitle)
        XCTAssertNil(state(menu: false, collapsed: false).collapsed)
        XCTAssertEqual(state(menu: false).collapsed?.text, "5h 80%")
        XCTAssertNil(state(menu: false).menuTitle)
        XCTAssertNil(state(collapsed: false).collapsed)
        XCTAssertEqual(state(alert: true).menuTitle, "5h 80%")
        XCTAssertNil(state(weekUsed: 99, alert: true).collapsed)
    }

    func testReadingWithOptionalTimingDoesNotInventResetOrWindowLength() {
        XCTAssertEqual(state(weekUsed: nil, shortDuration: nil, shortReset: nil).menuTitle, "Quota 80%")
        XCTAssertEqual(state(weekUsed: nil, shortReset: nil).collapsed?.window, "5h")
        XCTAssertNil(state(weekUsed: nil, shortDuration: nil, shortReset: 1_900_000_000).collapsed)
    }

    func testExplicitAccountLimitDoesNotInventZeroRemaining() {
        let limited = state(reached: true)
        XCTAssertEqual(limited.menuTitle, "Limit reached")
        XCTAssertEqual(limited.collapsed?.isUrgent, true)
        XCTAssertTrue(limited.menuDescription.contains("Week: 70% remaining"))
    }
}
