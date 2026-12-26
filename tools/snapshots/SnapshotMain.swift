import AppKit
import SwiftUI

/// Draws the real interface of the Mac app with sample data into PNG files. No window appears and no phone
/// is needed. Comparing the pictures from before and after a change shows what it did to the views.
///
/// `sh tools/mac_snapshots.sh` builds this together with the sources of the app and runs it in every
/// language. `tools/site_shots.py` and `tools/readme_images.py` make the pictures of the website and the
/// README from the result. They find the snapshots by their names.
///
///   --out <folder>       where the PNG files go
///   --sample en|tr|de    language of the sample data; `-AppleLanguages` sets the one of the interface
///   --flaws              also show what can go wrong: a transfer that failed, one that is not finished, a
///                        missing permission. Off by default, so that the website shows no red errors.
///
/// Known limit: switches and progress bars are drawn grey, because the window is not on screen.
@main
struct SnapshotMain {
    private let folder: URL
    private let texts: SampleTexts
    private let withFlaws: Bool

    static func main() {
        guard let snapshots = SnapshotMain(arguments: CommandLine.arguments) else {
            printError("usage: PocketBridgeSnapshots --out <dir> [--sample en|tr|de] [--flaws]")
            exit(2)
        }
        try? FileManager.default.createDirectory(at: snapshots.folder, withIntermediateDirectories: true)
        // No icon in the Dock, and nothing takes the focus away from the user.
        NSApplication.shared.setActivationPolicy(.prohibited)
        snapshots.drawAll()
        print("== Snapshots ready: \(snapshots.folder.path)")
    }

    /// Nil without an output folder.
    private init?(arguments: [String]) {
        func value(after option: String) -> String? {
            guard let index = arguments.firstIndex(of: option), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        guard let path = value(after: "--out") else { return nil }
        folder = URL(fileURLWithPath: path, isDirectory: true)
        texts = SampleTexts.inLanguage(value(after: "--sample") ?? "en")
        withFlaws = arguments.contains("--flaws")
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }

    // MARK: Pictures

    private func drawAll() {
        for colorScheme in [ColorScheme.light, .dark] {
            drawTabs(colorScheme)
            drawOverviewWithBanners(colorScheme)
            drawCallCard(colorScheme)
            drawPopover(colorScheme)
        }
        drawTabsWithoutPhone()
    }

    private func drawTabs(_ colorScheme: ColorScheme) {
        for (index, tab) in AppTab.allCases.enumerated() {
            draw(MainView(state: sampleState(), initialTab: tab), number: index + 1, name: tab.rawValue,
                 height: 620, colorScheme: colorScheme)
        }
    }

    /// The banners for an incoming call and a verification code, above the overview.
    private func drawOverviewWithBanners(_ colorScheme: ColorScheme) {
        let state = sampleState()
        state.activeCall = incomingCall
        state.lastOtp = DetectedOtp(code: "739105", source: "SMS — \(texts.bankMessage.sender)", detectedAt: Date())
        // The main view alone needs 580 points. With the banners it would be squeezed and cut off at 620.
        draw(MainView(state: state, initialTab: .overview), number: 11, name: "CallAndCode",
             height: 760, colorScheme: colorScheme)
    }

    private func drawCallCard(_ colorScheme: ColorScheme) {
        draw(FloatingCallCardView(call: incomingCall, state: sampleState()), number: 12, name: "IncomingCallCard",
             width: 350, height: nil, colorScheme: colorScheme)
    }

    private func drawPopover(_ colorScheme: ColorScheme) {
        draw(MenuBarPopoverView(state: sampleState(), onOpenMain: {}, onQuit: {}), number: 13, name: "Popover",
             width: 320, height: nil, colorScheme: colorScheme)
    }

    /// Before the first connection: the tabs that then have nothing to show.
    private func drawTabsWithoutPhone() {
        let state = emptyState()
        let tabs: [AppTab] = [.overview, .messages, .notifications, .calls, .photos, .transfer, .mirror]
        for (index, tab) in tabs.enumerated() {
            draw(MainView(state: state, initialTab: tab), number: 90 + index, name: "Empty-\(tab.rawValue)",
                 height: 620, colorScheme: .light)
        }
    }

    private var incomingCall: CallInfo {
        CallInfo(state: "ringing", number: texts.contacts[0].number, contactName: texts.contacts[0].name)
    }

    // MARK: State

    /// A new state for every picture, so that none depends on the ones before it.
    private func sampleState() -> AppState {
        let state = emptyState()
        state.fillWithSampleData(texts, withFlaws: withFlaws)
        return state
    }

    /// In demo mode the state connects to no phone, asks for no permission and leaves the caches of the
    /// installed app alone.
    private func emptyState() -> AppState {
        let state = AppState(demo: true)
        // The app stores this setting, so without this line the pictures would show what the last run left.
        // It has to come before the sample data: switched on while a phone is connected, clipboard sync
        // starts to watch the real pasteboard and would read what the user copies meanwhile.
        state.autoClipboardSync = true
        return state
    }

    // MARK: Files

    /// - Parameter height: nil = as high as the content.
    private func draw(_ view: some View, number: Int, name: String, width: CGFloat = 960, height: CGFloat?,
                      colorScheme: ColorScheme) {
        guard let png = SnapshotRenderer.png(of: view, width: width, height: height, colorScheme: colorScheme) else {
            return
        }
        let style = colorScheme == .dark ? "dark" : "light"
        let file = folder.appendingPathComponent(String(format: "%@-%02d-%@.png", style, number, name))
        do {
            try png.write(to: file)
        } catch {
            Self.printError("could not write \(file.lastPathComponent): \(error.localizedDescription)")
        }
    }
}
