import AppKit
import SwiftUI

/// Creates what the user sees outside the SwiftUI views: the menus, the menu bar item with its popover, the
/// main window, and the small panel that floats above other apps during a call.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let appState = AppState()
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var popoverContent: NSHostingController<MenuBarPopoverView>!
    private var mainWindow: NSWindow!
    private var callPanel: NSPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = MainMenu.make()
        createStatusItem()
        createPopover()
        appState.onMenuBarNeedsUpdate = { [weak self] in self?.refreshStatusItem() }
        appState.onActiveCallChanged = { [weak self] call in self?.updateCallPanel(call) }
        refreshStatusItem()
        createMainWindow()
        showMainWindow()
    }

    /// A click on the Dock icon brings the window back after it was closed.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    /// Runs whichever way the app is quit: in the popover, with ⌘Q, in the Dock or by logging out. The app ends as
    /// soon as this returns, so nothing in here may be put off.
    func applicationWillTerminate(_ notification: Notification) {
        appState.disconnect()
        appState.disconnectHandsFree()
        AppState.removeUnfinishedFiles()
    }

    // MARK: Main window

    private func createMainWindow() {
        let window = NSWindow(contentViewController: NSHostingController(rootView: MainView(state: appState)))
        window.title = "PocketBridge"
        window.titlebarAppearsTransparent = false
        window.setContentSize(NSSize(width: 960, height: 620))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.center()
        window.isReleasedWhenClosed = false // it is shown again later
        mainWindow = window
    }

    private func showMainWindow() {
        mainWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Menu bar

    private func createStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
    }

    /// The icon shows whether the phone is connected, the text next to it the phone's battery level.
    private func refreshStatusItem() {
        guard let button = statusItem.button else { return }
        let isConnected = appState.connectionState.isConnected
        button.image = NSImage(systemSymbolName: isConnected ? "iphone.radiowaves.left.and.right" : "iphone.slash",
                               accessibilityDescription: "PocketBridge")
        if isConnected, let level = appState.batteryLevel {
            button.title = " " + L("%ld%%", level)
        } else {
            button.title = ""
        }
    }

    private func createPopover() {
        popoverContent = NSHostingController(rootView: MenuBarPopoverView(
            state: appState,
            onOpenMain: { [weak self] in
                self?.popover.performClose(nil)
                self?.showMainWindow()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        ))
        // The popover has to follow the size of its content. With a fixed height it was positioned for
        // that height and then shrank to the content, which moved its top edge and the arrow far below
        // the menu bar.
        popoverContent.sizingOptions = [.preferredContentSize]

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = popoverContent
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        // Give it the size of the current content first, so that it opens at its final height.
        popoverContent.view.layoutSubtreeIfNeeded()
        let size = popoverContent.view.fittingSize
        if size.width > 0, size.height > 0 {
            popover.contentSize = size
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Call panel

    /// Shows the call, or closes the panel when there is none.
    private func updateCallPanel(_ call: CallInfo?) {
        guard let call = call else {
            callPanel?.orderOut(nil)
            callPanel = nil
            return
        }
        let card = FloatingCallCardView(call: call, state: appState)
        if let content = callPanel?.contentViewController as? NSHostingController<FloatingCallCardView> {
            content.rootView = card // a new controller would move the panel
        } else {
            callPanel = makeCallPanel(with: card)
        }
        callPanel?.orderFrontRegardless()
    }

    /// A borderless panel in the top right corner of the screen. It takes no focus from the app the user
    /// is working in and is visible in every space, also next to an app in full screen.
    private func makeCallPanel(with card: FloatingCallCardView) -> NSPanel {
        let size = NSSize(width: 350, height: 78)
        let margin: CGFloat = 16
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.worksWhenModal = true // the phone can ring while the user is choosing a file to send
        panel.contentViewController = NSHostingController(rootView: card)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.maxX - size.width - margin, y: screen.maxY - size.height - margin))
        }
        return panel
    }
}
