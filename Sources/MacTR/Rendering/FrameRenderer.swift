// FrameRenderer.swift — Protocol for display set renderers
//
// Each display set implements this protocol.
// The frame loop calls render() to get a CGImage, then encodes it to JPEG.

import CoreGraphics
import CThermalSensor
import Foundation
import ImageIO

// MARK: - Protocol

protocol FrameRenderer {
    /// Render a full 1920x480 frame. Returns CGImage in device orientation.
    func render() -> CGImage?
}

// MARK: - Incremental frames

/// Which part of a frame differs from the one before it.
enum DirtyRegion: Equatable {
    /// No assumption can be made: treat every pixel as new.
    case everything
    /// Only these rectangles changed. Whole pixels, inside the frame, in
    /// top-left-origin coordinates — the layout the bitmap has in memory.
    case rects([CGRect])
}

/// One composed frame, handed out while the renderer still holds its lock.
///
/// `context` is the renderer's own working raster, not a copy; it is only
/// meaningful for the duration of the closure it is passed to.
struct RenderedFrame {
    let context: CGContext
    let dirty: DirtyRegion
    /// Counts every frame composed into `context`. A consumer that sees a gap
    /// missed a frame's dirty region and must treat this one as `.everything`.
    let serial: UInt64
}

/// Turns composed frames into the JPEG the panel wants — upside down and
/// brightened — doing work only for the pixels that changed.
///
/// The encoder used to be handed a finished image and start from nothing every
/// frame: copy it, rotate it, brighten it, encode it. Three of those four are
/// whole-frame passes over 3.6 MB to carry forward a picture that, at an
/// animation cadence, is 95% the same as the last one. This keeps the rotated,
/// brightened raster between frames and patches just the dirty rectangles, so
/// the only whole-frame work left is the JPEG encode itself.
///
/// Not thread-safe; owned by the frame loop.
final class PanelFrameEncoder {
    private let width: Int
    private let height: Int
    private let output: UnsafeMutablePointer<UInt8>

    // What the kept raster currently reflects. Any change means starting over.
    private var lastSerial: UInt64?
    private var lastBrightness: Int?
    private var lastRotate180: Bool?

    private var lastGoodQuality = JPEGEncoder.stillQuality
    private var reportedOversize = false

    init(width: Int = Layout.width, height: Int = Layout.height) {
        self.width = width
        self.height = height
        output = .allocate(capacity: width * height * 4)
        output.initialize(repeating: 0, count: width * height * 4)
    }

    deinit {
        output.deallocate()
    }

    /// Fold `frame` into the kept raster. Call inside the renderer's lock —
    /// this is the only point at which `frame.context` is read.
    ///
    /// Returns false if the frame cannot be used (wrong size or layout).
    @discardableResult
    func absorb(_ frame: RenderedFrame, brightness: Int, rotate180: Bool) -> Bool {
        let context = frame.context
        guard context.width == width, context.height == height,
              context.bytesPerRow == width * 4,
              let raw = context.data
        else { return false }
        let source = UnsafePointer(raw.assumingMemoryBound(to: UInt8.self))
        let factor = Double(Brightness.factor(for: brightness))

        let continuous = lastSerial.map { $0 &+ 1 == frame.serial } ?? false
        let sameSettings = lastBrightness == brightness && lastRotate180 == rotate180
        let rects: [CGRect]
        if continuous, sameSettings, case .rects(let dirty) = frame.dirty {
            rects = dirty
        } else {
            rects = [CGRect(x: 0, y: 0, width: width, height: height)]
        }

        for rect in rects {
            let clamped = rect.integral.intersection(
                CGRect(x: 0, y: 0, width: width, height: height))
            guard !clamped.isNull, !clamped.isEmpty else { continue }
            mactrProcessRect(
                source, output, width, height,
                Int(clamped.minX), Int(clamped.minY),
                Int(clamped.width), Int(clamped.height),
                rotate180 ? 1 : 0, factor)
        }

        lastSerial = frame.serial
        lastBrightness = brightness
        lastRotate180 = rotate180
        return true
    }

    /// JPEG of the kept raster as it stands after the last `absorb`.
    /// `maxQuality` is `JPEGEncoder.motionQuality` for a frame that has a
    /// refresh to catch.
    func jpeg(
        maxBytes: Int = maxJPEGSize,
        maxQuality: Double = JPEGEncoder.stillQuality
    ) -> Data? {
        autoreleasepool {
            // Wraps the raster without copying it. Safe because the image is
            // consumed here, synchronously, before the next `absorb` writes.
            guard let provider = CGDataProvider(
                dataInfo: nil, data: output, size: width * height * 4,
                releaseData: { _, _, _ in }),
                let image = CGImage(
                    width: width, height: height,
                    bitsPerComponent: 8, bitsPerPixel: 32,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(
                        rawValue: CGBitmapInfo.byteOrder32Big.rawValue
                            | CGImageAlphaInfo.noneSkipLast.rawValue),
                    provider: provider, decode: nil,
                    shouldInterpolate: false, intent: .defaultIntent)
            else { return nil }
            return JPEGEncoder.encodeFitting(
                image, maxBytes: maxBytes, maxQuality: maxQuality,
                lastGoodQuality: &lastGoodQuality,
                reportedOversize: &reportedOversize)
        }
    }

    /// The kept raster's bytes. Test seam.
    var processedBytes: [UInt8] {
        Array(UnsafeBufferPointer(start: output, count: width * height * 4))
    }
}

// MARK: - JPEG Encoding

enum JPEGEncoder {

    // One reusable RGBA raster replaces the old Core Image brightness pipeline.
    // CIContext retained per-frame intermediates on the always-on LCD path.
    nonisolated(unsafe) private static var processingCtx: CGContext?
    private static let encodeLock = NSLock()

    /// Where the quality search starts. Frame size barely moves between frames,
    /// so restarting at 0.9 every time re-encoded the whole image several times
    /// per frame just to rediscover the same answer. Guarded by `encodeLock`.
    nonisolated(unsafe) private static var lastGoodQuality = 0.9

    /// One line, not one per frame: if a frame cannot be made to fit, neither
    /// can the next one, and the loop runs several times a second.
    nonisolated(unsafe) private static var reportedOversize = false

    /// The quality a still frame is encoded at, and the ceiling of the search.
    static let stillQuality = 0.9

    /// The quality of a frame sent at the panel's ceiling of 24 a second.
    ///
    /// There the size of a frame is time: the panel takes in about 9 MB/s, and
    /// a frame still arriving when its refresh comes round is shown a refresh
    /// late. At 0.9 a busy dashboard is 247 KB and its transfer ends some 9 ms
    /// before that deadline — close enough that one frame in several hundred
    /// missed it on the panel this was measured on. At 0.8 it is 210 KB and
    /// ends 13 ms before; none missed. The eye gets little for the extra
    /// bytes: luma is 47 dB from the original at 0.8 against 49 dB at 0.9,
    /// and both are held back far more by the 4:2:0 chroma ImageIO applies at
    /// every quality.
    static let motionQuality = 0.8

    /// Encode a CGImage to JPEG for the LCD, optionally rotating 180° and
    /// brightening. Reduces quality if over 650KB (matches Python behavior).
    ///
    /// `maxQuality` caps where the quality search may start; see
    /// `stillQuality`.
    ///
    /// `rotate180` says plainly what it does. It used to be called `rotate`
    /// with the inverted meaning — `if !rotate { …rotate… }`, defaulting to
    /// `true` — so the parameter name, its default and the doc comment all
    /// contradicted each other. The panel is normally mounted upside down
    /// relative to the rendered frame, and the user-facing "Rotate 180°"
    /// switch is for panels mounted the other way up, so it *disables* this.
    static func encode(
        _ image: CGImage,
        brightness: Int = 1,
        rotate180: Bool = true,
        maxBytes: Int = maxJPEGSize,
        maxQuality: Double = stillQuality
    ) -> Data? {
        encodeLock.lock()
        defer { encodeLock.unlock() }
        return autoreleasepool {
            let w = image.width
            let h = image.height
            var finalImage = image

            if rotate180 || brightness > 1 {
                if processingCtx == nil
                    || processingCtx!.width != w
                    || processingCtx!.height != h
                {
                    // Opaque (RGBX): the frame has no transparency left to
                    // carry, and ImageIO flattens an alpha channel against
                    // white before it can encode — a full extra pass per frame.
                    let colorSpace = CGColorSpaceCreateDeviceRGB()
                    processingCtx = CGContext(
                        data: nil,
                        width: w,
                        height: h,
                        bitsPerComponent: 8,
                        bytesPerRow: w * 4,
                        space: colorSpace,
                        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                            | CGImageAlphaInfo.noneSkipLast.rawValue)
                }
                guard let ctx = processingCtx, let raw = ctx.data else { return nil }
                // Copied upright, then turned over in place. Asking Core
                // Graphics to draw through a 180° transform sends every pixel
                // down its resampling path; reversing the buffer is a memcpy's
                // worth of work for the same bytes.
                ctx.saveGState()
                ctx.setBlendMode(.copy)
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                ctx.restoreGState()

                let bytes = raw.assumingMemoryBound(to: UInt8.self)
                if rotate180 {
                    mactrRotate180(bytes, w * h)
                }
                if brightness > 1 {
                    mactrMultiplyRGB(
                        bytes, w * h,
                        Double(Brightness.factor(for: brightness)))
                }
                guard let processed = ctx.makeImage() else { return nil }
                finalImage = processed
            }

            return encodeFitting(
                finalImage, maxBytes: maxBytes, maxQuality: maxQuality,
                lastGoodQuality: &lastGoodQuality,
                reportedOversize: &reportedOversize)
        }
    }

    /// `image` with the brightness pass applied and nothing else: what the
    /// panel is sent at `level`, before JPEG. For previews and documentation.
    static func brightened(_ image: CGImage, level: Int) -> CGImage? {
        guard level > 1 else { return image }
        guard let ctx = CGContext(
            data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                | CGImageAlphaInfo.noneSkipLast.rawValue),
            let raw = ctx.data
        else { return nil }
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        mactrMultiplyRGB(
            raw.assumingMemoryBound(to: UInt8.self), image.width * image.height,
            Double(Brightness.factor(for: level)))
        return ctx.makeImage()
    }

    /// Encode to JPEG, stepping quality down until it fits. Resumes just above
    /// the last quality that worked so the value drifts back up when frames
    /// get cheaper, without re-probing from 0.9 every time.
    ///
    /// The two `inout`s are the caller's memory between frames: the static
    /// encoder above keeps one pair, each `PanelFrameEncoder` its own.
    static func encodeFitting(
        _ image: CGImage,
        maxBytes: Int,
        maxQuality: Double,
        lastGoodQuality: inout Double,
        reportedOversize: inout Bool
    ) -> Data? {
        var quality = startingQuality(lastGood: lastGoodQuality, cap: maxQuality)
        while quality > 0.3 {
            if let data = jpegData(from: image, quality: quality),
               data.count <= maxBytes
            {
                lastGoodQuality = quality
                return data
            }
            quality -= 0.05
        }
        lastGoodQuality = 0.3
        // The floor was returned unchecked, so a frame that will not fit at
        // any quality still reached the wire and made LYProtocol throw
        // frameTooLarge — which the engine cannot tell apart from a real USB
        // failure. Drop the frame instead and let the next one try.
        guard let atFloor = jpegData(from: image, quality: 0.3),
              atFloor.count <= maxBytes
        else {
            if !reportedOversize {
                reportedOversize = true
                log("[JPEG] Frame exceeds \(maxBytes) bytes even at minimum"
                    + " quality; dropping it. Logged once.")
            }
            return nil
        }
        return atFloor
    }

    /// Where the quality search begins: one step above the last quality that
    /// fit, so it recovers after a heavy frame, but never above `cap`.
    static func startingQuality(lastGood: Double, cap: Double) -> Double {
        min(lastGood + 0.05, cap)
    }

    private static func jpegData(from image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data, "public.jpeg" as CFString, 1, nil)
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
