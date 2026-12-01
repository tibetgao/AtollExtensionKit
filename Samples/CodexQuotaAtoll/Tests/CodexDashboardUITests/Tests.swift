import AppKit
import Network
import WebKit
import XCTest
@testable import CodexQuotaAtoll
import CodexQuotaCore

@MainActor
final class CodexDashboardUITests: XCTestCase {
    func testStockSDKAcceptsEveryFixtureDescriptor() throws {
        let preferences = CodexDashboardPreferences(persistent: false)
        let presenter = AtollQuotaPresenter(
            preferences: preferences, bridgeCredentials: CodexDashboardBridgeCredentials(), bridgePort: 55_321
        )
        for enabled in [false, true] {
            for option in CodexDisplayOption.allCases { preferences.set(option, enabled: enabled) }
            for fixture in [DashboardFixture.empty, .populated, .showcase] {
                let descriptor = presenter.makeDescriptor(try fixture.snapshot())
                // The host validates the descriptor after decoding the RPC payload.
                let data = try JSONEncoder().encode(descriptor)
                let decoded = try JSONDecoder().decode(type(of: descriptor), from: data)
                let tab = try XCTUnwrap(decoded.tab)
                let content = try XCTUnwrap(tab.webContent)
                XCTAssertLessThanOrEqual(content.html.utf8.count, 20_000, fixture.rawValue)
                XCTAssertTrue(decoded.isValid, fixture.rawValue)
                XCTAssertEqual(decoded.id, "codex-dashboard")
                XCTAssertEqual(decoded.bundleIdentifier, "com.tibetgao.CodexQuotaAtoll")
                XCTAssertEqual(tab.title, "Codex")
                XCTAssertEqual(tab.contentLayout, .contentOnly)
                XCTAssertTrue(tab.allowWebInteraction)
                XCTAssertTrue(content.allowLocalhostRequests)
                XCTAssertFalse(content.allowRemoteRequests)
            }
        }
    }

    func testShowcaseCardsAndDisplaySettings() async throws {
        let page = try await DashboardPage.open(.showcase)
        defer { page.close() }

        try await page.waitFor("""
            document.querySelector('.sessionDetail .title')?.textContent === 'Package build failed'
            && document.querySelector('.subtask .lineage')?.textContent === 'reviewer · Review release'
            && document.querySelector('.subtask .chip')?.textContent.includes('18.5 tok/s')
            """)
        try await page.click(".gear")
        try await page.waitFor("document.querySelector('#palette.open')?.getBoundingClientRect().height > 0")

        let options: [(CodexDisplayOption, Bool)] = [
            (.collapsedUsage, false), (.menuBarUsage, false), (.showSpeed, true),
            (.expandWhenNeeded, true), (.errorSound, false)
        ]
        for (option, initial) in options {
            let selector = "input[data-option='\(option.rawValue)']"
            let box = "document.querySelector(\"\(selector)\")"
            try await page.waitFor("\(box)?.checked === \(initial)")
            try await page.click(selector)
            try await page.waitFor("!\(box).disabled && \(box).checked === \(!initial)")
            XCTAssertEqual(page.preferences.isEnabled(option), !initial, option.rawValue)
        }
        try await page.waitFor("""
            document.querySelectorAll('.working').length === 2
            && !document.querySelector('#body').textContent.includes('tok/s')
            """)
        try await page.click("input[data-option='showSpeed']")
        try await page.waitFor("document.querySelector('.subtask .chip')?.textContent.includes('18.5 tok/s')")

        let usage = CodexUsageIndicatorState(
            quota: try DashboardFixture.showcase.snapshot().quota,
            menuBarEnabled: page.preferences.isEnabled(.menuBarUsage),
            collapsedEnabled: page.preferences.isEnabled(.collapsedUsage), deferToAlert: false
        )
        XCTAssertEqual(usage.menuTitle, "Week 20%")
        XCTAssertEqual(usage.collapsed?.text, "Week 20%")

        try await page.click(".gear")
        try await page.click(".historyToggle")
        try await page.waitFor("document.querySelector('#history .session b')?.textContent === 'Cancelled experiment'")
        try await page.click("#history .session")
        try await page.waitFor("""
            document.querySelector('#history .sessionDetail .title')?.textContent === 'Cancelled experiment'
            && Array.from(document.querySelectorAll('#body > .sessionDetail .title'))
                    .some(title => title.textContent === 'Package build failed')
            """)
    }

    func testHistoryPaginatesPreviewsAndClearsWhenQuotaDisappears() async throws {
        let page = try await DashboardPage.open(.populated)
        defer { page.close() }

        try await page.waitFor("""
            Array.from(document.querySelectorAll('#quotas b'), b => b.textContent).join(',') === '75%,20%'
            && document.querySelectorAll('#history .session').length === 5
            """)
        let verticalInHistory = try await page.wheelReachedParent(deltaX: 0, deltaY: 16)
        let horizontalInHistory = try await page.wheelReachedParent(deltaX: 16, deltaY: 0)
        XCTAssertFalse(verticalInHistory)
        XCTAssertTrue(horizontalInHistory)
        for count in [10, 15] {
            try await page.evaluate("document.getElementById('body').scrollTop = document.getElementById('body').scrollHeight")
            try await page.waitFor("""
                document.getElementById('body').scrollTop > 0
                && document.querySelectorAll('#history .session').length === \(count)
                """)
        }
        try await page.click("#history .session:nth-of-type(15)")
        try await page.waitFor("""
            document.querySelector('.sessionDetail .title')?.textContent === 'Example session 15'
            && document.querySelector('.sessionDetail .result')?.textContent.includes('Synthetic session preview')
            """)

        let stale = try DashboardFixture.populated.snapshot(at: Date().addingTimeInterval(-660))
        try await page.show(stale)
        try await page.waitFor("""
            document.getElementById('fresh').dataset.stale === 'true'
            && document.querySelectorAll('#quotas b').length === 0
            && document.querySelector('.sessionDetail .title')?.textContent === 'Example session 15'
            """)

        try await page.show(DashboardFixture.empty.snapshot())
        try await page.waitFor("""
            document.getElementById('quotas').textContent.includes('QUOTA UNAVAILABLE')
            && document.getElementById('fresh').dataset.stale === 'false'
            && document.querySelectorAll('#quotas b, #history .session, .sessionDetail').length === 0
            && document.getElementById('body').scrollHeight === document.getElementById('body').clientHeight
            """)
        let verticalWhenEmpty = try await page.wheelReachedParent(deltaX: 0, deltaY: 16)
        XCTAssertTrue(verticalWhenEmpty)
    }
}

/// The page runs the shipped dashboard script against a real HTTP listener with synthetic data.
@MainActor
private final class DashboardPage {
    let preferences: CodexDashboardPreferences
    let server: CodexInteractionServer
    private let web: WKWebView
    private let window: NSWindow

    static func open(_ fixture: DashboardFixture) async throws -> DashboardPage {
        let snapshot = try fixture.snapshot()
        let preferences = CodexDashboardPreferences(persistent: false)
        for _ in 0..<8 {
            let number = UInt16.random(in: 49_152...65_535)
            let server = CodexInteractionServer(
                preferences: preferences, allowsActions: false, port: NWEndpoint.Port(rawValue: number)!
            )
            do {
                try await server.start()
            } catch NWError.posix(.EADDRINUSE) {
                server.stop()
                continue
            }
            server.update(snapshot: snapshot)
            let presenter = AtollQuotaPresenter(
                preferences: preferences, bridgeCredentials: server.access.credentials, bridgePort: number
            )
            guard let content = presenter.makeDescriptor(snapshot).tab?.webContent else {
                server.stop()
                throw CocoaError(.coderValueNotFound)
            }
            return DashboardPage(preferences: preferences, server: server, html: content.html)
        }
        throw NWError.posix(.EADDRINUSE)
    }

    private init(preferences: CodexDashboardPreferences, server: CodexInteractionServer, html: String) {
        self.preferences = preferences
        self.server = server
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let frame = NSRect(x: -12_000, y: -12_000, width: 500, height: 236)
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        web = WKWebView(frame: NSRect(origin: .zero, size: frame.size), configuration: configuration)
        window.contentView = web
        window.setFrameOrigin(frame.origin)
        window.orderBack(nil)
        web.loadHTMLString(html, baseURL: nil)
    }

    @discardableResult
    func evaluate(_ expression: String) async throws -> Any? {
        try await web.evaluateJavaScript(expression)
    }

    func click(_ selector: String) async throws {
        try await evaluate("document.querySelector(\"\(selector)\").click()")
    }

    func show(_ snapshot: CodexDashboardSnapshot) async throws {
        server.update(snapshot: snapshot)
        // WebKit throttles timers for off-screen windows. Run the page's normal HTTP refresh now.
        _ = try await web.callAsyncJavaScript("await refresh()", arguments: [:], in: nil, contentWorld: .page)
    }

    func wheelReachedParent(deltaX: Int, deltaY: Int) async throws -> Bool {
        let result = try await evaluate("""
            (() => {
                const viewport = document.getElementById('body')
                const parent = viewport.parentElement
                let received = false
                function observe() { received = true }
                parent.addEventListener('wheel', observe)
                viewport.dispatchEvent(new WheelEvent('wheel', {bubbles: true, deltaX: \(deltaX), deltaY: \(deltaY)}))
                parent.removeEventListener('wheel', observe)
                return received
            })()
            """)
        return try XCTUnwrap(result as? Bool)
    }

    func waitFor(_ predicate: String) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            if try await evaluate("Boolean(\(predicate))") as? Bool == true { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let diagnostic = try await evaluate("""
            [document.readyState, document.getElementById('fresh')?.textContent,
             document.querySelectorAll('#history .session').length + ' history rows',
             document.querySelectorAll('.working').length + ' active cards'].join(', ')
            """)
        throw NSError(domain: "CodexDashboardUITests", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Dashboard state: \(String(describing: diagnostic)). Expected: \(predicate)"])
    }

    func close() {
        web.stopLoading()
        window.close()
        server.stop()
    }
}
