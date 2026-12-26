import AppKit

/// Starts the Mac app. The entry point has a file of its own because `tools/mac_snapshots.sh` compiles
/// all other sources together with a main program that renders pictures of the views.
@main
struct PocketBridgeLauncher {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
