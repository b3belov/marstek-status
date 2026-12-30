import AppKit
import Network
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSMenuDelegate, NSMenuItemValidation,
                         UNUserNotificationCenterDelegate {
    private let model = AppViewModel()
    private let updates = ReleaseUpdates()
    private let networkMonitor = NWPathMonitor()
    private let popover = NSPopover()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var globalMouseMonitor: Any?
    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Marstek Status", action: #selector(quit), keyEquivalent: "q").target = self
        return menu
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
        }
        let hostingController = NSHostingController(rootView: PopoverRootView(model: model, updates: updates))
        hostingController.sizingOptions = .preferredContentSize
        popover.contentViewController = hostingController
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Marstek Status"
        }
        model.statusBarUpdateHandler = { [weak self] in self?.updateStatusItem() }
        updateStatusItem()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        model.start()
        networkMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor [weak self] in self?.model.networkDidChange() }
        }
        networkMonitor.start(queue: .main)
        updates.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        networkMonitor.cancel()
        updates.stop()
        stopMouseMonitor()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func popoverDidClose(_ notification: Notification) { stopMouseMonitor() }

    func menuDidClose(_ menu: NSMenu) {
        if statusItem.menu === menu { statusItem.menu = nil }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(refreshNow) { return model.isConfigured && !model.isPolling }
        return true
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        mainMenu.addItem(editItem)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        NSApp.mainMenu = mainMenu
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            popover.performClose(nil)
            statusItem.menu = contextMenu
            sender.performClick(nil)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover(relativeTo: sender)
        }
    }

    private func showPopover(relativeTo button: NSStatusBarButton) {
        guard !popover.isShown else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        stopMouseMonitor()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.popover.performClose(nil) }
        }
    }

    private func stopMouseMonitor() {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        globalMouseMonitor = nil
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        StatusBarRenderer.update(button, sample: model.isOnline ? model.sample : nil,
                                 settings: model.settings, isConfigured: model.isConfigured)
    }

    @objc private func refreshNow() { model.refreshNow() }

    @objc private func openSettings() {
        model.page = .settings
        model.updateLaunchAtLoginStatus()
        if let button = statusItem.button { showPopover(relativeTo: button) }
    }

    private func openDashboard() {
        model.page = .dashboard
        if let button = statusItem.button { showPopover(relativeTo: button) }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc nonisolated private func didWake(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.model.refreshNow(force: true) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let userInfo = response.notification.request.content.userInfo
        if let tag = userInfo[ReleaseUpdates.notificationReleaseTagKey] as? String {
            await MainActor.run { _ = NSWorkspace.shared.open(ReleaseUpdates.pageURL(for: tag)) }
        } else if userInfo[PowerFlowNotifier.notificationFlowStateKey] != nil {
            await MainActor.run { self.openDashboard() }
        }
    }
}
