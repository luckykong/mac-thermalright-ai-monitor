import CoreGraphics
import CThermalSensor
import Foundation
import ImageIO
import Testing
@testable import MacTR

@Suite("Brightness preserves colour")
struct BrightnessTests {

    /// Runs one RGBA pixel through the brightness pass exactly as the encoder
    /// does. Direct, so the assertions are not blurred by JPEG's colour
    /// round-trip — that is covered separately below.
    private func brighten(
        _ rgb: (Int, Int, Int), level: Int
    ) -> (r: Int, g: Int, b: Int) {
        var pixel: [UInt8] = [
            UInt8(rgb.0), UInt8(rgb.1), UInt8(rgb.2), 255,
        ]
        pixel.withUnsafeMutableBufferPointer { buffer in
            mactrMultiplyRGB(
                buffer.baseAddress, 1, Double(Brightness.factor(for: level)))
        }
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    @Test("A vivid colour keeps its channel ratios instead of clipping to white")
    func saturationSurvives() {
        // A soft pink — per-channel gain plus clipping made it
        // (255,255,255) at the default brightness.
        let pink = brighten((244, 150, 174), level: 5)
        #expect(pink.r >= 244 && pink.r <= 255)
        #expect(pink != (255, 255, 255))
        // One gain for all three channels keeps the ratios intact, to the
        // rounding of each.
        let gain = Double(pink.r) / 244
        #expect(abs(Double(pink.g) - 150 * gain) <= 1)
        #expect(abs(Double(pink.b) - 174 * gain) <= 1)

        let red = brighten((239, 68, 68), level: 5)
        #expect(red.r >= 239)
        #expect(red.r - red.g > 160, "a clipped red used to land near (255,152,128)")
        #expect(red.g == red.b)
    }

    /// The dashboard is light text on dark cards. Lifting the cards as far as
    /// everything else took body text from 5.2:1 to 3.4:1 at level 6.
    @Test("The background is lifted a third as far as the factor")
    func shadowsAreHeld() {
        let factor = Double(Brightness.factor(for: 6))
        let held = 1 + (factor - 1) * 0.3
        let card = brighten((20, 23, 34), level: 6)
        #expect(card.r == Int((20 * held).rounded()))
        #expect(card.g == Int((23 * held).rounded()))
        #expect(card.b == Int((34 * held).rounded()))

        // The middle of the range is what the setting is for.
        let middle = brighten((110, 110, 110), level: 6)
        #expect(Double(middle.r) > 110 * held + 15)
    }

    /// Multiply-and-clip sent every grey above 102 to white at level 6, so
    /// primary and secondary text ended up 1.14:1 apart.
    @Test("Two greys near the top are still two greys")
    func highlightsStayApart() {
        let primary = brighten((238, 242, 250), level: 6)
        let label = brighten((140, 148, 170), level: 6)
        #expect(primary.b - label.b >= 30)
        #expect(label.b > 170, "and the label did get brighter")

        let brightest = brighten((238, 242, 250), level: 10)
        let labelAtFull = brighten((140, 148, 170), level: 10)
        #expect(brightest.b - labelAtFull.b >= 20)
    }

    @Test("The curve only rises, never darkens and never passes the factor",
          arguments: 1...10)
    func curveIsMonotonic(level: Int) {
        let factor = Double(Brightness.factor(for: level))
        var previous = 0
        for value in 0...255 {
            let out = brighten((value, value, value), level: level).r
            #expect(out >= previous, "\(value) at level \(level)")
            #expect(out >= value, "\(value) at level \(level)")
            #expect(Double(out) <= (Double(value) * factor).rounded() + 0.5,
                    "\(value) at level \(level)")
            previous = out
        }
    }

    @Test("Brightness level 1 is a no-op")
    func level1IsIdentity() {
        #expect(brighten((244, 150, 174), level: 1) == (244, 150, 174))
    }

    @Test("Pure black stays black")
    func blackStaysBlack() {
        #expect(brighten((0, 0, 0), level: 10) == (0, 0, 0))
    }

    /// Builds a solid-colour image, runs it through the real encode path, and
    /// reads the colour back out of the JPEG.
    private func roundTrip(
        red: Int, green: Int, blue: Int, brightness: Int
    ) throws -> (r: Int, g: Int, b: Int) {
        try withExclusiveRendering {
            try exclusiveRoundTrip(
                red: red, green: green, blue: blue, brightness: brightness)
        }
    }

    private func exclusiveRoundTrip(
        red: Int, green: Int, blue: Int, brightness: Int
    ) throws -> (r: Int, g: Int, b: Int) {
        let width = 16
        let height = 16
        let context = try #require(CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(
            red: CGFloat(red) / 255, green: CGFloat(green) / 255,
            blue: CGFloat(blue) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let source = try #require(context.makeImage())

        let jpeg = try #require(JPEGEncoder.encode(
            source, brightness: brightness, rotate180: false))

        let decodeSource = try #require(
            CGImageSourceCreateWithData(jpeg as CFData, nil))
        let decoded = try #require(
            CGImageSourceCreateImageAtIndex(decodeSource, 0, nil))
        let readback = try #require(CGContext(
            data: nil, width: decoded.width, height: decoded.height,
            bitsPerComponent: 8, bytesPerRow: decoded.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        readback.draw(
            decoded,
            in: CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height))
        let pixels = try #require(readback.data)
            .assumingMemoryBound(to: UInt8.self)
        // Sample the middle, away from any block-edge ringing.
        let offset = (decoded.height / 2) * decoded.width * 4
            + (decoded.width / 2) * 4
        return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
    }

    /// A light, saturated pink is the worst case: with per-channel gain and
    /// clipping at the default brightness it came out of the encoder pure white.
    @Test("Pink survives the brightness pass instead of clipping to white")
    func pinkStaysPink() throws {
        let (r, g, b) = try roundTrip(red: 244, green: 150, blue: 174, brightness: 5)

        #expect(r > 235, "the brightest channel should reach the ceiling")
        #expect(r - g > 45, "pink must keep a clear red-over-green margin")
        #expect(b > g + 10, "and stay pink rather than turning orange")
    }

    @Test("Accent red stays red rather than washing out to salmon")
    func redStaysRed() throws {
        let (r, g, b) = try roundTrip(red: 239, green: 68, blue: 68, brightness: 5)

        #expect(r > 235)
        #expect(r - g > 130, "a washed-out red would sit near (255,152,128)")
        #expect(abs(g - b) < 25, "red's two low channels stay balanced")
    }

    /// The quality ladder used to return its 0.3 floor without re-checking the
    /// size, so a frame that fits at no quality still reached LYProtocol and
    /// made it throw `frameTooLarge`. AppState read that as a dead device,
    /// closed a healthy one and reconnected into the same frame forever.
    @Test("An unencodable frame is dropped rather than sent oversized")
    func oversizedFrameIsDropped() throws {
        try withExclusiveRendering {
            let width = 64
            let height = 64
            let context = try #require(CGContext(
                data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            // Per-pixel noise is the expensive case for JPEG: no run of flat colour
            // for the DCT to collapse, so it stays large even at minimum quality.
            for y in 0..<height {
                for x in 0..<width {
                    context.setFillColor(CGColor(
                        red: CGFloat((x &* 37 &+ y &* 91) % 255) / 255,
                        green: CGFloat((x &* 113 &+ y &* 17) % 255) / 255,
                        blue: CGFloat((x &* 59 &+ y &* 151) % 255) / 255,
                        alpha: 1))
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
            let source = try #require(context.makeImage())

            // 200 bytes is below any real JPEG's header, so no quality can fit it.
            #expect(JPEGEncoder.encode(
                source, brightness: 1, rotate180: false, maxBytes: 200) == nil)

            // The same image encodes fine against a realistic budget — proving the
            // nil above comes from the size guard, not from a broken encode path.
            let generous = try #require(JPEGEncoder.encode(
                source, brightness: 1, rotate180: false, maxBytes: maxJPEGSize))
            #expect(generous.count <= maxJPEGSize)
        }
    }
}
