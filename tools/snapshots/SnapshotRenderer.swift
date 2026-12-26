import AppKit
import SwiftUI

/// Draws one SwiftUI view into a PNG, the way it looks in the active window of the app. The view sits in a
/// window that never comes on screen. Runs on the main thread.
enum SnapshotRenderer {
    /// - Parameter height: nil = as high as the content, like the popover and the call card in the app.
    /// - Returns: nil if the view could not be drawn.
    static func png(of content: some View, width: CGFloat, height: CGFloat?, colorScheme: ColorScheme) -> Data? {
        let view = NSHostingView(
            rootView: content
                .environment(\.colorScheme, colorScheme)
                // Without this the prominent buttons are pale, as in a window of an inactive app.
                .environment(\.controlActiveState, .active)
                .frame(width: width, height: height)
                // Animations do not advance off screen; a transition would stay half-way.
                .transaction { $0.animation = nil }
                // `cacheDisplay` does not draw the background of the window itself.
                .background(Color(nsColor: .windowBackgroundColor))
        )
        let size = NSSize(width: width, height: height ?? view.fittingSize.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.frame = NSRect(origin: .zero, size: size)
        defer {
            window.contentView = nil
            window.close()
        }

        letLayoutSettle(in: view)
        return bitmap(of: view).flatMap(convertedToSRGB)?.representation(using: .png, properties: [:])
    }

    /// SwiftUI finishes its layout in the run loop, and nothing redraws an off-screen window by itself. So
    /// the run loop turns a few times here, with a drawing after each turn.
    private static func letLayoutSettle(in view: NSView) {
        for _ in 0..<12 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            _ = bitmap(of: view)
        }
    }

    private static func bitmap(of view: NSView) -> NSBitmapImageRep? {
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    /// `cacheDisplay` draws in the color profile of the display. The pictures must not depend on the
    /// display of the Mac they are made on.
    private static func convertedToSRGB(_ bitmap: NSBitmapImageRep) -> NSBitmapImageRep? {
        guard let converted = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: bitmap.pixelsWide, pixelsHigh: bitmap.pixelsHigh,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        converted.size = bitmap.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: converted)
        bitmap.draw(in: NSRect(origin: .zero, size: bitmap.size))
        NSGraphicsContext.restoreGraphicsState()
        return converted
    }
}
