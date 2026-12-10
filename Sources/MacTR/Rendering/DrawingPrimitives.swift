// DrawingPrimitives.swift — Core Graphics drawing utilities
//
// Ported from trcc_monitor.py drawing functions.
// All drawing uses CGContext directly for maximum control.

import AppKit
import CoreGraphics
import Foundation

enum Draw {

    // MARK: - Background

    /// Draw vertical gradient background.
    /// In flipped context: Y=0 is top, so bgTop at y=0, bgBot at y=height.
    static func gradientBackground(_ ctx: CGContext) {
        let colors = [Color.bgTop, Color.bgBot] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors, locations: [0, 1])
        else { return }

        ctx.saveGState()
        // Undo flip for gradient (drawLinearGradient uses native CG coords)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: 0, y: -CGFloat(Layout.height))
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: CGFloat(Layout.height)),
            end: CGPoint(x: 0, y: 0),
            options: [])
        ctx.restoreGState()
    }

    // MARK: - Card

    /// The rounded rectangle a group of readings sits on. Assumes a flipped
    /// context (Y=0 at top).
    ///
    /// Cards used to carry a 3 pt bar in a colour of their own along the top
    /// edge, with a glow under it: six hues in a row across the top of the
    /// panel, the most saturated thing on it, saying nothing.
    static func card(_ ctx: CGContext, rect: CGRect) {
        let path = CGPath(
            roundedRect: rect, cornerWidth: Layout.cardRadius,
            cornerHeight: Layout.cardRadius, transform: nil)
        ctx.setFillColor(Color.panelBG)
        ctx.addPath(path)
        ctx.fillPath()
    }

    // MARK: - Arc Gauge

    /// Draw an arc gauge (like speedometer).
    /// Assumes flipped context (Y=0 at top, like PIL).
    /// PIL arc: start=135°, sweep=270° clockwise.
    /// In flipped CG: clockwise in screen space = clockwise:false in CG API.
    static func arcGauge(
        _ ctx: CGContext, cx: Int, cy: Int, radius: Int,
        percent: Double, color: CGColor, colorDark: CGColor, thickness: CGFloat = 12
    ) {
        let r = CGFloat(radius)
        let center = CGPoint(x: CGFloat(cx), y: CGFloat(cy))

        // In flipped context, Y is inverted so angles go clockwise visually
        // PIL: start=135, end=135+270=405. CG flipped: use positive angles, clockwise=false
        let startAngle = CGFloat(135) * .pi / 180
        let fullEndAngle = CGFloat(135 + 270) * .pi / 180

        // Background arc
        ctx.setStrokeColor(colorDark)
        ctx.setLineWidth(thickness)
        ctx.setLineCap(.round)
        ctx.addArc(center: center, radius: r, startAngle: startAngle,
                   endAngle: fullEndAngle, clockwise: false)
        ctx.strokePath()

        // Foreground arc (percentage)
        if percent > 0 {
            let pct = min(percent, 100)
            let sweepAngle = startAngle + (fullEndAngle - startAngle) * CGFloat(pct / 100)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(thickness)
            ctx.setLineCap(.round)
            ctx.addArc(center: center, radius: r, startAngle: startAngle,
                       endAngle: sweepAngle, clockwise: false)
            ctx.strokePath()

            // End dot — in flipped context, sin goes downward (+Y)
            let dotR = thickness / 2
            let ex = CGFloat(cx) + r * cos(sweepAngle)
            let ey = CGFloat(cy) + r * sin(sweepAngle)
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: ex - dotR, y: ey - dotR,
                                       width: dotR * 2, height: dotR * 2))
        }
    }

    // MARK: - Bar

    /// Draw a rounded progress bar
    static func bar(
        _ ctx: CGContext, x: Int, y: Int, w: Int, h: Int,
        percent: Double, color: CGColor, bg: CGColor = Color.barBG
    ) {
        let radius = CGFloat(h) / 2

        // Background
        let bgRect = CGRect(x: x, y: y, width: w, height: h)
        ctx.setFillColor(bg)
        ctx.addPath(CGPath(roundedRect: bgRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()

        // Fill
        if percent > 0 {
            let pct = min(percent, 100)
            let fw = max(h, Int(Double(w) * pct / 100))
            let fillRect = CGRect(x: x, y: y, width: fw, height: h)
            ctx.setFillColor(color)
            ctx.addPath(CGPath(roundedRect: fillRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.fillPath()
        }
    }

    // MARK: - Text

    /// Draw text at position. Assumes context is already flipped (Y=0 at top).
    static func text(
        _ ctx: CGContext, _ string: String, x: Int, y: Int,
        font: NSFont, color: CGColor
    ) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(cgColor: color) ?? .white,
        ]
        let nsStr = string as NSString

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        nsStr.draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Draw centered text
    static func centeredText(
        _ ctx: CGContext, _ string: String, cx: Int, y: Int,
        font: NSFont, color: CGColor
    ) {
        // Measured with the font alone: colour does not affect advance widths,
        // and keying the cache on it would split every entry per colour.
        let x = CGFloat(cx) - TextMetrics.width(of: string, font: font) / 2
        text(ctx, string, x: Int(x), y: y, font: font, color: color)
    }

    /// Draw text ending at `right`. Returns where it starts, so a label can
    /// be set to its left.
    @discardableResult
    static func textRight(
        _ ctx: CGContext, _ string: String, right: Int, y: Int,
        font: NSFont, color: CGColor
    ) -> Int {
        let x = Int((CGFloat(right) - TextMetrics.width(of: string, font: font)).rounded(.down))
        text(ctx, string, x: x, y: y, font: font, color: color)
        return x
    }

    // MARK: - Line

    static func line(
        _ ctx: CGContext, from: CGPoint, to: CGPoint, color: CGColor, width: CGFloat = 1
    ) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.move(to: from)
        ctx.addLine(to: to)
        ctx.strokePath()
    }

    // MARK: - Network chart

    /// How tall a bar is for a rate, as a share of its half of the chart.
    ///
    /// Logarithmic against a fixed full scale of 100 MB/s: 10 KB/s is a fifth
    /// of the height, 1 MB/s three fifths, 10 MB/s four fifths. The chart used
    /// to be scaled to the tallest bar in its own window, so thirty seconds of
    /// 20 KB/s background chatter filled it exactly as a 30 MB/s download did
    /// and its shape said nothing about how much was moving. With a scale that
    /// does not move, height is the magnitude, and a glance reads it.
    static func networkBarShare(_ bytesPerSecond: Double) -> Double {
        guard bytesPerSecond > 0 else { return 0 }
        let fullScale = log10(1 + 100_000_000.0 / 1_000)
        return min(log10(1 + bytesPerSecond / 1_000) / fullScale, 1)
    }

    /// Draw a mirrored download/upload chart: download rising from the centre
    /// line, upload hanging from it.
    static func mirrorBarChart(
        _ ctx: CGContext,
        topValues: [Double], bottomValues: [Double],
        x: Int, y: Int, w: Int, h: Int,
        topColor: CGColor, bottomColor: CGColor
    ) {
        guard h > 12 else { return }
        let midY = CGFloat(y + h / 2)
        let halfH = CGFloat(h / 2)
        let count = max(topValues.count, bottomValues.count)
        guard count > 0 else { return }

        // Columns butt against each other on whole pixels. With a gap
        // between them, sixty columns in 234 pt came out 2.9 pt wide and a
        // pixel apart — a picket fence that shimmered more than it charted.
        func edge(_ index: Int) -> CGFloat {
            CGFloat(x) + (CGFloat(index) * CGFloat(w) / CGFloat(count)).rounded()
        }

        // Center axis
        ctx.setFillColor(Color.border)
        ctx.fill(CGRect(x: CGFloat(x), y: midY, width: CGFloat(w), height: 1))

        // Top columns (grow upward)
        ctx.setFillColor(topColor)
        for (i, val) in topValues.enumerated() {
            let barH = (CGFloat(networkBarShare(val)) * (halfH - 1)).rounded()
            if barH < 1 { continue }
            ctx.fill(CGRect(
                x: edge(i), y: midY - barH, width: edge(i + 1) - edge(i), height: barH))
        }

        // Bottom columns (grow downward)
        ctx.setFillColor(bottomColor)
        for (i, val) in bottomValues.enumerated() {
            let barH = (CGFloat(networkBarShare(val)) * (halfH - 1)).rounded()
            if barH < 1 { continue }
            ctx.fill(CGRect(
                x: edge(i), y: midY + 1, width: edge(i + 1) - edge(i), height: barH))
        }
    }

    /// A rate as a number and its unit, for setting the two in different
    /// sizes: ("12.4", "MB/s"). One decimal below a hundred of the unit and
    /// none above — "967 KB/s", not "967.0 KB/s".
    static func splitBytesPerSec(_ bps: Double) -> (value: String, unit: String) {
        func figure(_ value: Double) -> String {
            String(format: value < 99.95 ? "%.1f" : "%.0f", value)
        }
        if bps >= 1_000_000_000 { return (figure(bps / 1e9), "GB/s") }
        if bps >= 1_000_000 { return (figure(bps / 1e6), "MB/s") }
        if bps >= 1_000 { return (figure(bps / 1e3), "KB/s") }
        return (String(format: "%.0f", bps), "B/s")
    }

    /// Format bytes per second to human-readable string
    static func formatBytesPerSec(_ bps: Double) -> String {
        let parts = splitBytesPerSec(bps)
        return "\(parts.value) \(parts.unit)"
    }
}
