import AppKit

/// Draws the images of the sample data: app icons and photo thumbnails. They are encoded as image files,
/// because that is how they arrive from a phone.
enum SampleImages {
    /// A gradient with a bright circle, once per hue.
    static let photoThumbnails: [Data] =
        [0.58, 0.08, 0.33, 0.78, 0.55, 0.0, 0.14, 0.45, 0.65, 0.92, 0.27, 0.7].map(photoThumbnail(hue:))

    /// A white letter on a rounded square.
    static func appIcon(letter: String, color: NSColor) -> Data {
        pngData(width: 96, height: 96) { bounds in
            color.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 22, yRadius: 22).fill()
            let text = NSAttributedString(string: letter, attributes: [
                .font: NSFont.systemFont(ofSize: 54, weight: .bold),
                .foregroundColor: NSColor.white
            ])
            let textSize = text.size()
            text.draw(at: NSPoint(x: (bounds.width - textSize.width) / 2, y: (bounds.height - textSize.height) / 2))
        }
    }

    private static func photoThumbnail(hue: CGFloat) -> Data {
        pngData(width: 240, height: 300) { bounds in
            let brightColor = NSColor(calibratedHue: hue, saturation: 0.55, brightness: 0.85, alpha: 1)
            let darkColor = NSColor(calibratedHue: (hue + 0.12).truncatingRemainder(dividingBy: 1),
                                    saturation: 0.7, brightness: 0.45, alpha: 1)
            NSGradient(starting: brightColor, ending: darkColor)?.draw(in: bounds, angle: 65)
            NSColor.white.withAlphaComponent(0.18).setFill()
            NSBezierPath(ovalIn: NSRect(x: 150, y: 190, width: 70, height: 70)).fill()
        }
    }

    private static func pngData(width: CGFloat, height: CGFloat, draw: (NSRect) -> Void) -> Data {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        draw(NSRect(origin: .zero, size: image.size))
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return Data() }
        return bitmap.representation(using: .png, properties: [:]) ?? Data()
    }
}
