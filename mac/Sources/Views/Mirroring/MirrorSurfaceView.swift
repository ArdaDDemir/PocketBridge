import AppKit
import AVFoundation
import SwiftUI

/// Shows the mirrored phone screen in SwiftUI and reports what the user does on it with mouse and
/// keyboard. Positions are fractions (0–1) of the phone's screen, measured from its top left corner.
struct MirrorSurfaceView: NSViewRepresentable {
    let receiver: ScreenMirrorReceiver
    let onTap: (_ x: Double, _ y: Double) -> Void
    let onSwipe: (_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Void
    let onText: (_ text: String) -> Void
    let onKey: (_ key: String) -> Void

    func makeNSView(context: Context) -> InteractiveMirrorNSView {
        let view = InteractiveMirrorNSView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: InteractiveMirrorNSView, context: Context) {
        update(nsView)
    }

    private func update(_ view: InteractiveMirrorNSView) {
        view.show(receiver.displayLayer)
        view.videoSize = receiver.videoSize
        view.onTap = onTap
        view.onSwipe = onSwipe
        view.onText = onText
        view.onKey = onKey
    }
}

/// The AppKit view behind `MirrorSurfaceView`: hosts the video layer, maps clicks and drags to the
/// phone's screen and collects what is typed.
final class InteractiveMirrorNSView: NSView {
    var onTap: ((_ x: Double, _ y: Double) -> Void)?
    var onSwipe: ((_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Void)?
    /// Typed text, several letters at a time.
    var onText: ((_ text: String) -> Void)?
    /// A special key: "enter", "backspace" or "back".
    var onKey: ((_ key: String) -> Void)?
    /// Stream size; taps are mapped into the aspect-fit video rect, not the whole view.
    var videoSize: CGSize = .zero

    private var videoLayer: CALayer?
    private var dragStart: NSPoint?
    private var pendingText = ""
    private var flushWork: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("This view is only created in code")
    }

    // MARK: Video layer

    func show(_ newLayer: CALayer) {
        guard videoLayer !== newLayer else { return }
        videoLayer?.removeFromSuperlayer()
        videoLayer = newLayer
        newLayer.frame = bounds
        layer?.addSublayer(newLayer)
    }

    override func layout() {
        super.layout()
        // No implicit animation: the video must not trail behind while the window is being resized.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer?.frame = bounds
        CATransaction.commit()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self) // clicking the phone screen gives it the Mac keyboard
        dragStart = convert(event.locationInWindow, from: nil)
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart, bounds.width > 1, bounds.height > 1 else { return }
        let end = convert(event.locationInWindow, from: nil)
        dragStart = nil

        let video = videoRect()
        guard video.width > 1, video.height > 1 else { return }
        let from = Self.phonePosition(of: start, in: video)
        let to = Self.phonePosition(of: end, in: video)
        if hypot(end.x - start.x, end.y - start.y) < 8 {
            onTap?(from.x, from.y)
        } else {
            onSwipe?(from.x, from.y, to.x, to.y)
        }
    }

    /// AppKit counts y from the bottom, Android from the top.
    private static func phonePosition(of point: NSPoint, in video: CGRect) -> (x: Double, y: Double) {
        let x = Double((point.x - video.minX) / video.width)
        let y = 1.0 - Double((point.y - video.minY) / video.height)
        return (max(0.0, min(1.0, x)), max(0.0, min(1.0, y)))
    }

    private func videoRect() -> CGRect {
        guard videoSize.width > 0, videoSize.height > 0 else { return bounds }
        return AVMakeRect(aspectRatio: videoSize, insideRect: bounds)
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }

    /// The command of the Edit menu, so also ⌘V: types the text on the Mac's clipboard on the phone.
    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        flushText()
        onText?(String(text.prefix(4000)))
    }

    override func keyDown(with event: NSEvent) {
        // The menus have already had their turn: a shortcut that arrives here belongs to nobody.
        guard !event.modifierFlags.contains(.command) else {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 36, 76: // return, keypad enter
            sendKey("enter")
        case 51: // delete (backspace)
            sendKey("backspace")
        case 53: // escape = Android back
            sendKey("back")
        default:
            addTypedText(event.characters ?? "")
        }
    }

    private func sendKey(_ key: String) {
        flushText()
        onKey?(key)
    }

    private func addTypedText(_ characters: String) {
        // Drop control characters and function / arrow keys (private-use U+F700…U+F8FF).
        let text = String(characters.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
        }.map(Character.init))
        guard !text.isEmpty else { return }
        pendingText += text
        // Batch fast typing into one message, but keep it feeling immediate.
        flushWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushText() }
        flushWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }

    private func flushText() {
        flushWork?.cancel()
        flushWork = nil
        guard !pendingText.isEmpty else { return }
        let text = pendingText
        pendingText = ""
        onText?(text)
    }
}
