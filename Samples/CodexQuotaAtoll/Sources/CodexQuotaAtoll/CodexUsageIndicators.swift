import AppKit
import AtollExtensionKit
import CodexQuotaCore
import Foundation

@MainActor
final class CodexUsageIndicators {
    static let activityID = "codex-quota-indicator"

    // This connection serializes indicator requests independently of the dashboard and alerts.
    private let rpc = AtollRPCClient()
    private var statusItem: NSStatusItem?
    private var desired: CodexUsageIndicatorState.Reading?
    private var applied: CodexUsageIndicatorState.Reading?
    private var hostStateKnown = false
    private var publication: Task<Void, Never>?
    private var retryAfter = Date.distantPast
    private var stopped = false

    func update(quota: CodexQuotaSnapshot?, menuBarEnabled: Bool, collapsedEnabled: Bool, deferToAlert: Bool) async {
        guard !stopped else { return }
        let state = CodexUsageIndicatorState(quota: quota, menuBarEnabled: menuBarEnabled,
                                            collapsedEnabled: collapsedEnabled, deferToAlert: deferToAlert)
        updateMenu(title: state.menuTitle, description: state.menuDescription)
        await publish(state.collapsed)
    }

    func stop() async {
        stopped = true
        updateMenu(title: nil, description: "")
        retryAfter = .distantPast
        await publish(nil)
        await rpc.close()
    }

    private func updateMenu(title: String?, description: String) {
        guard let title else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        if statusItem == nil {
            NSApplication.shared.setActivationPolicy(.accessory)
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            let icon = NSImage(systemSymbolName: "circle.hexagongrid.fill", accessibilityDescription: "Codex")
            icon?.isTemplate = true
            item.button?.image = icon
            item.button?.imagePosition = .imageLeading
            item.button?.setAccessibilityLabel("Codex quota")
            statusItem = item
        }
        guard let button = statusItem?.button else { return }
        if button.title != title { button.title = title }
        if button.toolTip != description {
            button.toolTip = description
            button.setAccessibilityValue(description)
        }
    }

    private func publish(_ reading: CodexUsageIndicatorState.Reading?) async {
        if desired != reading {
            desired = reading
            retryAfter = .distantPast
        }
        if let publication { await publication.value; return }
        guard (!hostStateKnown || desired != applied), Date() >= retryAfter else { return }
        let task = Task { await reconcile() }
        publication = task
        await task.value
    }

    private func reconcile() async {
        defer { publication = nil }
        while !hostStateKnown || desired != applied {
            let target = desired
            do {
                if let target {
                    // Stock Atoll replaces an activity with the same bundle and ID.
                    try await rpc.present(descriptor(for: target))
                } else {
                    // The host persists activities across process exits. Remove our
                    // previous value even on a cold start with both displays disabled.
                    try await rpc.dismiss(activityID: Self.activityID)
                }
                applied = target
                hostStateKnown = true
            } catch {
                hostStateKnown = false
                if desired != target { continue }
                retryAfter = Date().addingTimeInterval(15)
                return
            }
        }
    }

    private func descriptor(for reading: CodexUsageIndicatorState.Reading) -> AtollLiveActivityDescriptor {
        AtollLiveActivityDescriptor(
            id: Self.activityID,
            bundleIdentifier: AtollRPCClient.bundleIdentifier,
            priority: reading.isUrgent ? .normal : .low,
            title: "Codex quota",
            subtitle: reading.limitReached ? "Limit reached" : "\(reading.window) · \(reading.percentRemaining)% remaining",
            leadingIcon: .symbol(name: "circle.hexagongrid.fill", size: 15),
            trailingContent: .text(reading.text, font: .monospacedDigit(size: 11, weight: .medium)),
            accentColor: reading.isUrgent ? .orange : .accent,
            allowsMusicCoexistence: true,
            sneakPeekConfig: AtollSneakPeekConfig(enabled: false)
        )
    }
}
