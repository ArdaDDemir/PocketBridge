import AppKit

/// The menus at the top of the screen. What matters most about them are the shortcuts: ⌘C, ⌘V and ⌘A in a
/// text field are commands of the Edit menu, and without that menu they do nothing.
enum MainMenu {

    static func make() -> NSMenu {
        let windowMenu = menu(L("Window"), [
            item(L("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(L("Zoom"), #selector(NSWindow.performZoom(_:))),
            .separator(),
            item(L("Bring All to Front"), #selector(NSApplication.arrangeInFront(_:)))
        ])
        NSApp.windowsMenu = windowMenu // macOS adds the open windows

        let menuBar = NSMenu()
        for menu in [appMenu, fileMenu, editMenu, windowMenu] {
            menuBar.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu
        }
        return menuBar
    }

    private static var appMenu: NSMenu {
        menu("PocketBridge", [
            item(L("About PocketBridge"), #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item(L("Hide PocketBridge"), #selector(NSApplication.hide(_:)), "h"),
            item(L("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item(L("Show All"), #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item(L("Quit PocketBridge"), #selector(NSApplication.terminate(_:)), "q")
        ])
    }

    private static var fileMenu: NSMenu {
        menu(L("File"), [
            item(L("Close Window"), #selector(NSWindow.performClose(_:)), "w")
        ])
    }

    private static var editMenu: NSMenu {
        menu(L("Edit"), [
            item(L("Undo"), Selector(("undo:")), "z"),
            item(L("Redo"), Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item(L("Cut"), #selector(NSText.cut(_:)), "x"),
            item(L("Copy"), #selector(NSText.copy(_:)), "c"),
            item(L("Paste"), #selector(NSText.paste(_:)), "v"),
            item(L("Select All"), #selector(NSText.selectAll(_:)), "a")
        ])
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.items = items
        return menu
    }

    /// Without a target, a command goes to whatever has the focus: the text field, the window or the app.
    private static func item(_ title: String, _ command: Selector, _ key: String = "",
                             _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: command, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
