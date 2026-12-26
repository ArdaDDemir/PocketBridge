import AVFoundation
import CoreMedia

/// Decodes an H.264 stream with the system's hardware decoder and shows it on `displayLayer`.
///
/// `show` and `restartFrameCount` are called on the network thread, and the callbacks run there. The
/// video renderer of the layer is thread-safe, so frames go to it directly instead of waiting for the
/// main thread, which may be busy with the UI.
final class H264Renderer {
    let displayLayer = AVSampleBufferDisplayLayer()

    /// Width and height in pixels; called whenever the phone describes its video, e.g. after a rotation.
    var onVideoSize: ((_ width: Int, _ height: Int) -> Void)?
    /// Called about once per second.
    var onFramesPerSecond: ((Int) -> Void)?
    /// The decoder has failed and needs a keyframe to recover. Called at most once per second.
    var onKeyframeNeeded: (() -> Void)?

    private var sequenceParameters: Data?
    private var pictureParameters: Data?
    private var format: CMVideoFormatDescription?

    private var frameCount = 0
    private var frameCountStart = Date()
    private var lastKeyframeRequest = Date.distantPast

    init() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = .black
    }

    // MARK: Session control

    /// Starts over for a new stream, which describes its video again.
    func forgetFormat() {
        sequenceParameters = nil
        pictureParameters = nil
        format = nil
    }

    func restartFrameCount() {
        frameCount = 0
        frameCountStart = Date()
    }

    /// Removes the last picture from the screen.
    func clearPicture() {
        displayLayer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }

    // MARK: Decoding

    /// Shows one encoded frame.
    /// - Parameter stream: NAL units separated by start codes (H.264 Annex B), as Android's encoder
    ///   produces them.
    func show(_ stream: Data) {
        var slices: [Data] = []
        for unit in Self.splitNALUnits(stream) where !unit.isEmpty {
            switch unit[0] & 0x1F { // NAL unit type
            case 7:
                sequenceParameters = unit
                updateFormat()
            case 8:
                pictureParameters = unit
                updateFormat()
            case 1, 5: // picture data, 5 = part of a keyframe
                slices.append(unit)
            default:
                break
            }
        }
        guard let format = format, !slices.isEmpty,
              let sampleBuffer = try? Self.makeSampleBuffer(slices: slices, format: format) else { return }
        countFrame()
        enqueue(sampleBuffer)
    }

    /// The size and coding settings of the video are spread over two NAL units; both are needed.
    private func updateFormat() {
        guard let sps = sequenceParameters, let pps = pictureParameters,
              let newFormat = try? CMVideoFormatDescription(h264ParameterSets: [sps, pps]) else { return }
        let oldSize = format?.dimensions
        let newSize = newFormat.dimensions
        format = newFormat
        if let oldSize = oldSize, oldSize.width != newSize.width || oldSize.height != newSize.height {
            // Rotation / resize: drop frames queued for the old size.
            displayLayer.sampleBufferRenderer.flush()
        }
        onVideoSize?(Int(newSize.width), Int(newSize.height))
    }

    private func enqueue(_ sampleBuffer: CMSampleBuffer) {
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed {
            renderer.flush()
            let now = Date()
            if now.timeIntervalSince(lastKeyframeRequest) > 1.0 {
                lastKeyframeRequest = now
                onKeyframeNeeded?()
            }
        }
        renderer.enqueue(sampleBuffer)
    }

    private func countFrame() {
        frameCount += 1
        let now = Date()
        if now.timeIntervalSince(frameCountStart) >= 1.0 {
            onFramesPerSecond?(frameCount)
            frameCount = 0
            frameCountStart = now
        }
    }

    /// Packs the picture data of one frame for the decoder, which expects a 4-byte length in front of
    /// every NAL unit instead of a start code.
    private static func makeSampleBuffer(slices: [Data], format: CMVideoFormatDescription) throws -> CMSampleBuffer {
        var data = Data()
        for slice in slices {
            withUnsafeBytes(of: UInt32(slice.count).bigEndian) { data.append(contentsOf: $0) }
            data.append(slice)
        }
        let block = try CMBlockBuffer(length: data.count)
        try data.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        let sampleBuffer = try CMSampleBuffer(dataBuffer: block, formatDescription: format, numSamples: 1,
                                              sampleTimings: [], sampleSizes: [data.count])
        // Live video: show every frame at once instead of at a presentation time.
        sampleBuffer.sampleAttachments[0][.displayImmediately] = true
        return sampleBuffer
    }

    /// Splits a byte stream at its start codes (00 00 01 or 00 00 00 01).
    private static func splitNALUnits(_ stream: Data) -> [Data] {
        let bytes = [UInt8](stream)
        var units: [Data] = []
        var unitStart: Int?
        var index = 0
        while index < bytes.count {
            let codeLength = startCodeLength(in: bytes, at: index)
            if codeLength == 0 {
                index += 1
                continue
            }
            if let start = unitStart, index > start {
                units.append(Data(bytes[start..<index]))
            }
            index += codeLength
            unitStart = index
        }
        if let start = unitStart, start < bytes.count {
            units.append(Data(bytes[start...]))
        }
        return units
    }

    private static func startCodeLength(in bytes: [UInt8], at index: Int) -> Int {
        guard index + 2 < bytes.count, bytes[index] == 0, bytes[index + 1] == 0 else { return 0 }
        if bytes[index + 2] == 1 { return 3 }
        if index + 3 < bytes.count && bytes[index + 2] == 0 && bytes[index + 3] == 1 { return 4 }
        return 0
    }
}
