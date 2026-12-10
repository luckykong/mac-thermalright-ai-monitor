// MonitorRenderer+SystemCards.swift — the six cards down the left of the
// panel: CPU, GPU, memory, network, the custom script card and the clock.

import AppKit
import CoreGraphics
import Foundation

extension MonitorRenderer {

    // MARK: - Card geometry

    /// One card, and the box inside its padding.
    struct CardFrame: Equatable {
        let x: Int
        let y: Int
        let w: Int
        let h: Int
        var padding = Layout.cardPadding

        var left: Int { x + padding }
        var right: Int { x + w - padding }
        var innerWidth: Int { w - 2 * padding }
        var bottom: Int { y + h - padding }
        var centerX: Int { x + w / 2 }
        var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
        /// One of the two full-height cards on the right, as opposed to a
        /// card of the grid.
        var isLarge: Bool { h == Layout.panelHeight }
    }

    static func topCard(_ column: Int) -> CardFrame {
        CardFrame(
            x: Layout.systemColumnX(column), y: Layout.panelY,
            w: Layout.systemColumnWidth, h: Layout.systemTopHeight)
    }

    static func bottomCard(_ column: Int) -> CardFrame {
        CardFrame(
            x: Layout.systemColumnX(column), y: Layout.systemBottomY,
            w: Layout.systemColumnWidth, h: Layout.systemBottomHeight)
    }

    /// The two full-height cards on the right.
    static func largeCard(_ column: Int) -> CardFrame {
        CardFrame(
            x: Layout.agentCardX(column), y: Layout.panelY,
            w: Layout.agentCardWidth, h: Layout.panelHeight,
            padding: Layout.agentCardPadding)
    }

    static var cpuCard: CardFrame { topCard(0) }
    static var gpuCard: CardFrame { topCard(1) }
    static var memoryCard: CardFrame { topCard(2) }
    static var networkCard: CardFrame { bottomCard(0) }

    // The four cards that trade places between the two layouts — see
    // `LayoutMode`. Everything that draws on one of them, or says what part
    // of the frame it covers, asks here.

    static func clockCard(_ layout: LayoutMode) -> CardFrame {
        layout == .ambient ? largeCard(0) : bottomCard(2)
    }

    static func scriptCard(_ layout: LayoutMode) -> CardFrame {
        layout == .ambient ? largeCard(1) : bottomCard(1)
    }

    static func agentCard(_ index: Int, _ layout: LayoutMode) -> CardFrame {
        layout == .ambient ? bottomCard(1 + index) : largeCard(index)
    }

    /// A card's title and, level with it on the right, one caption.
    func drawCardTitle(
        _ ctx: CGContext, card: CardFrame, title: String,
        caption: String? = nil, captionColor: CGColor = Color.textL
    ) {
        let titleFont = card.isLarge
            ? Fonts.system(26, weight: .semibold) : TypeScale.title
        let captionFont = card.isLarge
            ? Fonts.system(20, weight: .medium) : TypeScale.caption
        var titleWidth = CGFloat(card.innerWidth)
        if let caption, !caption.isEmpty {
            let left = Draw.textRight(
                ctx, caption, right: card.right,
                y: card.y + (card.isLarge ? 17 : 16),
                font: captionFont, color: captionColor)
            titleWidth = CGFloat(left - card.left - 10)
        }
        Draw.text(
            ctx, truncate(title, font: titleFont, maxW: titleWidth),
            x: card.left, y: card.y + (card.isLarge ? 11 : 12),
            font: titleFont, color: Color.textS)
    }

    /// The red edge of a card whose reading has gone critical.
    ///
    /// Colour inside a card says which number to look at; this says which
    /// card, from across the room. Kept for the conditions that are rare and
    /// that something can be done about — a chip past 100 °C, memory the
    /// system is struggling for, a disk nearly full — and not for load,
    /// which pegs for minutes at a time in every build and is no fault.
    func drawCriticalEdge(_ ctx: CGContext, card: CardFrame) {
        let width: CGFloat = 2
        let radius = Layout.cardRadius - width / 2
        ctx.setStrokeColor(Color.red)
        ctx.setLineWidth(width)
        ctx.addPath(CGPath(
            roundedRect: card.rect.insetBy(dx: width / 2, dy: width / 2),
            cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.strokePath()
    }

    // MARK: - The three gauge cards
    //
    // CPU, GPU and memory share one arrangement, so the eye learns it once:
    // a ring with the percentage inside it on the left, the card's second
    // reading large to its right, and a strip of detail along the bottom.

    /// Where the detail strip's text row and its bars sit below the card top.
    static let stripTextY = 143
    static let stripBarY = 169

    /// The ring and the number in it: 104 pt across, the number 40 pt — the
    /// one figure on each card that has to be read from furthest away.
    func drawGauge(
        _ ctx: CGContext, card: CardFrame, percent: Double, level: Color.Level
    ) {
        let cx = card.left + 52
        let cy = card.y + 95
        Draw.arcGauge(
            ctx, cx: cx, cy: cy, radius: 46, percent: percent,
            color: level.fill, colorDark: Color.barBG, thickness: 12)
        Draw.centeredText(
            ctx, String(format: "%.0f", percent), cx: cx, y: cy - 30,
            font: TypeScale.gauge, color: Color.textW)
        Draw.centeredText(
            ctx, "%", cx: cx, y: cy + 10,
            font: TypeScale.caption, color: Color.textL)
    }

    /// The readings to the right of the ring: a caption, the value under it
    /// in the card's largest type, and one smaller pair below.
    func drawReadings(
        _ ctx: CGContext, card: CardFrame,
        label: String, labelColor: CGColor = Color.textL,
        value: String, unit: String? = nil, valueColor: CGColor = Color.textW,
        secondLabel: String? = nil, secondValue: String? = nil
    ) {
        let x = card.left + 120
        let width = CGFloat(card.right - x)
        Draw.text(ctx, truncate(label, font: TypeScale.caption, maxW: width),
                  x: x, y: card.y + 47, font: TypeScale.caption, color: labelColor)
        Draw.text(ctx, value, x: x, y: card.y + 63,
                  font: TypeScale.reading, color: valueColor)
        if let unit {
            let valueWidth = TextMetrics.width(of: value, font: TypeScale.reading)
            Draw.text(ctx, unit, x: x + Int(valueWidth) + 4, y: card.y + 78,
                      font: TypeScale.unit, color: Color.textS)
        }
        guard let secondValue else { return }
        var valueX = x
        if let secondLabel {
            Draw.text(ctx, secondLabel, x: x, y: card.y + 112,
                      font: TypeScale.caption, color: Color.textL)
            valueX += Int(TextMetrics.width(of: secondLabel, font: TypeScale.caption)) + 7
        }
        Draw.text(
            ctx,
            truncate(secondValue, font: TypeScale.value,
                     maxW: CGFloat(card.right - valueX)),
            x: valueX, y: card.y + 108, font: TypeScale.value, color: Color.textW)
    }

    func drawCPUContent(
        _ ctx: CGContext,
        cpu: CPUSnapshot,
        temp: TemperatureSnapshot,
        sys: SystemSnapshot? = nil,
        language: AppLanguage
    ) {
        let card = Self.cpuCard
        // How long the machine has been up is this card's caption, as the
        // chip is the GPU card's and the installed memory the memory card's.
        // It used to share the fan's row on the clock card, and went missing
        // whenever the fan speed ran to four digits.
        drawCardTitle(
            ctx, card: card, title: "CPU",
            caption: sys.map {
                AppLocalization.format(
                    .uptimeLine, language: language,
                    Self.uptimeText(seconds: $0.uptimeSeconds, language: language))
            })
        drawGauge(
            ctx, card: card, percent: cpu.total,
            level: Color.level(forPercent: cpu.total))

        let temperature = temp.cpuTemp
        drawReadings(
            ctx, card: card,
            label: language.text(.cpuTemperature),
            value: temperature.map { String(format: "%.0f°C", $0) } ?? "N/A",
            valueColor: temperature.map { Color.level(forTemperature: $0).text }
                ?? Color.textD,
            secondLabel: language.text(.cpuLoad),
            secondValue: String(format: "%.1f", cpu.loadAvg.0))

        drawCoreStrip(
            ctx, values: cpu.perCore, pCoreCount: cpu.pCoreCount,
            x: card.left, y: card.y + 150, w: card.innerWidth,
            h: card.bottom - (card.y + 150))
        if Self.thermalEdges(temp).cpu { drawCriticalEdge(ctx, card: card) }
    }

    /// "2天 9时" / "2d 9h", or hours and minutes on the first day.
    static func uptimeText(seconds: Int, language: AppLanguage) -> String {
        let hours = max(seconds, 0) / 3600
        let minutes = (max(seconds, 0) % 3600) / 60
        if language == .simplifiedChinese {
            return hours >= 24
                ? "\(hours / 24)天 \(hours % 24)时" : "\(hours)时 \(minutes)分"
        }
        return hours >= 24
            ? "\(hours / 24)d \(hours % 24)h" : "\(hours)h \(minutes)m"
    }

    /// Which of the two temperature cards wear a red edge.
    ///
    /// Not a matter of degrees: an M4 Pro with every core busy sits at
    /// 100–105 °C for as long as the job runs, and macOS calls that nominal.
    /// The figure turns red there, as it always has. The edge waits for macOS
    /// itself to report thermal pressure — the point at which it is holding
    /// the machine back — and then marks the CPU card, where load and
    /// temperature are read, and the GPU card too if that is what is hot.
    static func thermalEdges(_ temp: TemperatureSnapshot) -> (cpu: Bool, gpu: Bool) {
        guard temp.thermalState >= ProcessInfo.ThermalState.serious.rawValue
        else { return (false, false) }
        let gpuHot = temp.gpuTemp
            .map { Color.level(forTemperature: $0) == .critical } ?? false
        return (true, gpuHot)
    }

    func drawGPUContent(
        _ ctx: CGContext,
        gpu: GPUSnapshot?,
        temp: TemperatureSnapshot,
        language: AppLanguage
    ) {
        let card = Self.gpuCard
        guard let gpu, gpu.available else {
            drawCardTitle(ctx, card: card, title: "GPU")
            Draw.centeredText(ctx, "N/A", cx: card.centerX, y: card.y + 78,
                              font: Fonts.system(30, weight: .semibold), color: Color.textD)
            return
        }
        // "Apple M4 Pro" under a card titled GPU on a Mac: the maker's name
        // is the part nobody needs.
        let chip = gpu.name.hasPrefix("Apple ")
            ? String(gpu.name.dropFirst(6)) : gpu.name
        drawCardTitle(ctx, card: card, title: "GPU", caption: chip)
        drawGauge(
            ctx, card: card, percent: Double(gpu.deviceUtil),
            level: Color.level(forPercent: Double(gpu.deviceUtil)))

        let usedGB = Double(gpu.memUsedMB) / 1024
        drawReadings(
            ctx, card: card,
            label: language.text(.cpuTemperature),
            value: temp.gpuTemp.map { String(format: "%.0f°C", $0) } ?? "N/A",
            valueColor: temp.gpuTemp.map { Color.level(forTemperature: $0).text }
                ?? Color.textD,
            secondLabel: language.text(.gpuMemory),
            secondValue: String(format: usedGB < 10 ? "%.1f GB" : "%.0f GB", usedGB))

        let gap = 14
        let slot = (card.innerWidth - gap) / 2
        drawLabeledMiniBar(
            ctx, label: language.text(.gpuRender), value: Double(gpu.rendererUtil),
            x: card.left, y: card.y, w: slot)
        drawLabeledMiniBar(
            ctx, label: language.text(.gpuTiler), value: Double(gpu.tilerUtil),
            x: card.left + slot + gap, y: card.y, w: slot)
        if Self.thermalEdges(temp).gpu { drawCriticalEdge(ctx, card: card) }
    }

    func drawMemoryContent(
        _ ctx: CGContext,
        mem: MemorySnapshot,
        language: AppLanguage
    ) {
        let card = Self.memoryCard
        let bytesPerGB = 1024.0 * 1024 * 1024
        let totalGB = Double(mem.total) / bytesPerGB
        let usedGB = Double(mem.total > mem.available ? mem.total - mem.available : 0) / bytesPerGB
        let pct = mem.total > 0 ? mem.percent : 0
        let level = Color.level(forPressure: mem.pressure)

        drawCardTitle(
            ctx, card: card, title: language.text(.memory),
            caption: String(format: "%.0f GB", totalGB))
        drawGauge(ctx, card: card, percent: pct, level: level)

        let pressureText = mem.pressure >= 4 ? language.text(.memoryCritical)
            : (mem.pressure >= 2
                ? language.text(.memoryPressure)
                : language.text(.memoryNormal))
        let swapGB = Double(mem.swapUsed) / bytesPerGB
        drawReadings(
            ctx, card: card,
            label: pressureText,
            labelColor: level == .normal ? Color.textL : level.text,
            value: String(format: usedGB < 100 ? "%.1f" : "%.0f", usedGB),
            unit: "GB",
            secondLabel: mem.swapAvailable ? language.text(.memorySwap) : nil,
            secondValue: mem.swapAvailable
                ? String(format: swapGB < 10 ? "%.1f GB" : "%.0f GB", swapGB) : nil)

        // What the used share is made of. The bar's unfilled end is what is
        // still available, which the ring and the reading already give.
        let segments: [(L10nKey, Double, CGColor)] = [
            (.memoryActive, Double(mem.active) / bytesPerGB, Color.segmentA),
            (.memoryWired, Double(mem.wired) / bytesPerGB, Color.segmentB),
            (.memoryCompressed, Double(mem.compressed) / bytesPerGB, Color.segmentC),
        ]
        // A swatch and the whole word. The legend was one character and a
        // number per segment — "活 23.7 常 6.5 压 7.9 可 25.2" — which took
        // knowing the abbreviations to read at all.
        var legendX = card.left
        let swatch = 10
        for segment in segments {
            let label = language.text(segment.0)
            ctx.setFillColor(segment.2)
            ctx.addPath(CGPath(
                roundedRect: CGRect(
                    x: legendX, y: card.y + Self.stripTextY + 5,
                    width: swatch, height: swatch),
                cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.fillPath()
            Draw.text(ctx, label, x: legendX + swatch + 5, y: card.y + Self.stripTextY,
                      font: TypeScale.caption, color: Color.textS)
            legendX += swatch + 5
                + Int(TextMetrics.width(of: label, font: TypeScale.caption)) + 11
        }
        drawStackedBar(
            ctx,
            values: segments.map(\.1), colors: segments.map(\.2), total: totalGB,
            x: card.left, y: card.y + Self.stripBarY - 1, w: card.innerWidth, h: 12)
        if level == .critical { drawCriticalEdge(ctx, card: card) }
    }

    // MARK: - Network

    func drawNetworkContent(
        _ ctx: CGContext,
        network: NetworkSnapshot?,
        rxHistory: [Double],
        txHistory: [Double],
        sampleInterval: Double,
        language: AppLanguage
    ) {
        let card = Self.networkCard
        guard let network, network.available else {
            drawCardTitle(ctx, card: card, title: language.text(.network))
            Draw.centeredText(ctx, "N/A", cx: card.centerX, y: card.y + 100,
                              font: Fonts.system(30, weight: .semibold), color: Color.textD)
            return
        }

        // Pad startup history on the left so bar width stays stable instead of
        // rendering a handful of oversized columns during the first 30 seconds.
        let rxValues = paddedNetworkHistory(rxHistory, sampleInterval: sampleInterval)
        let txValues = paddedNetworkHistory(txHistory, sampleInterval: sampleInterval)

        // The highest rate in the window, either way: the one absolute figure
        // to hold the chart's bars against.
        let peak = max(rxValues.max() ?? 0, txValues.max() ?? 0)
        drawCardTitle(
            ctx, card: card, title: language.text(.network),
            caption: "\(language.text(.networkPeak)) \(Draw.formatBytesPerSec(peak))")

        drawRate(ctx, arrow: "↓", rate: network.rxBytesPerSec,
                 x: card.left, y: card.y + 44, color: Color.accent)
        drawRate(ctx, arrow: "↑", rate: network.txBytesPerSec,
                 x: card.left, y: card.y + 80, color: Color.accentSoft)

        let chartY = card.y + 122
        Draw.mirrorBarChart(
            ctx,
            topValues: rxValues, bottomValues: txValues,
            x: card.left, y: chartY, w: card.innerWidth, h: card.bottom - chartY,
            topColor: Color.accent, bottomColor: Color.accentSoft)
    }

    /// One direction's live rate: an arrow in the colour its bars are drawn
    /// in, the number, the unit. Arrows rather than "下载" and "上传" — they
    /// are the same in every language and are read before a word is.
    func drawRate(
        _ ctx: CGContext, arrow: String, rate: Double,
        x: Int, y: Int, color: CGColor
    ) {
        let parts = Draw.splitBytesPerSec(rate)
        let numberFont = Fonts.system(28, weight: .bold)
        Draw.text(ctx, arrow, x: x, y: y + 3,
                  font: Fonts.system(24, weight: .bold), color: color)
        Draw.text(ctx, parts.value, x: x + 28, y: y,
                  font: numberFont, color: Color.textW)
        Draw.text(
            ctx, parts.unit,
            x: x + 28 + Int(TextMetrics.width(of: parts.value, font: numberFont)) + 6,
            y: y + 9, font: TypeScale.unit, color: Color.textS)
    }

    func paddedNetworkHistory(
        _ values: [Double],
        sampleInterval: Double
    ) -> [Double] {
        let expectedSamples = max(1, Int(ceil(30 / max(sampleInterval, 0.1))))
        let recent = Array(values.suffix(expectedSamples))
        let padded = Array(repeating: 0, count: max(expectedSamples - recent.count, 0))
            + recent
        guard padded.count != networkGraphBars else { return padded }

        // Resample the mode-dependent 30-second history to a stable 60 bars.
        return (0..<networkGraphBars).map { index in
            let source = min(
                Int(Double(index) / Double(networkGraphBars) * Double(padded.count)),
                padded.count - 1)
            return padded[source]
        }
    }

    // MARK: - Custom script

    func drawCustomScriptContent(
        _ ctx: CGContext,
        snapshot: CustomScriptSnapshot,
        language: AppLanguage,
        fontMode: CustomScriptFontMode,
        layout: LayoutMode = .work,
        now: Date
    ) {
        let card = Self.scriptCard(layout)
        // On the large card everything is set a size up, and the automatic
        // body type has room to grow to its largest.
        let large = card.isLarge

        // One caption beside the title says how the last run went: how long
        // ago when it worked, what is wrong when it did not. It was a green
        // "● 成功" up here and "上次 41 秒前" along the bottom — two lines to
        // say that nothing needs looking at.
        let stateText: String
        let stateColor: CGColor
        switch snapshot.state {
        case .succeeded:
            stateText = snapshot.lastRunAt
                .map { ageText(since: $0, now: now, language: language) } ?? ""
            stateColor = Color.textL
        case .running:
            stateText = language.text(.scriptStateRun); stateColor = Color.accent
        case .failed, .timedOut, .missing, .invalid:
            stateText = language.text(.scriptStateError); stateColor = Color.redText
        case .ready:
            stateText = language.text(.scriptStateReady); stateColor = Color.textL
        case .disabled:
            stateText = language.text(.scriptStateOff); stateColor = Color.textD
        case .unconfigured:
            stateText = language.text(.scriptStateSetup); stateColor = Color.orange
        }
        drawCardTitle(
            ctx, card: card, title: snapshot.title.uppercased(),
            caption: stateText, captionColor: stateColor)

        if snapshot.state == .disabled || snapshot.state == .unconfigured {
            let primary = snapshot.state == .disabled
                ? language.text(.scriptOff) : language.text(.addScript)
            let middle = card.y + card.h / 2
            Draw.centeredText(ctx, primary, cx: card.centerX, y: middle - 31,
                              font: Fonts.system(large ? 34 : 24, weight: .semibold),
                              color: snapshot.state == .disabled ? Color.textD : Color.orange)
            Draw.centeredText(
                ctx,
                snapshot.state == .disabled
                    ? language.text(.enableInSettings)
                    : language.text(.customCardSettingsPath),
                cx: card.centerX, y: middle + (large ? 20 : 5),
                font: large ? Fonts.system(20, weight: .medium) : TypeScale.caption,
                color: Color.textL)
            return
        }

        var bodyY = card.y + (large ? 58 : 46)
        if let message = snapshot.message,
           [.failed, .timedOut, .missing, .invalid].contains(snapshot.state)
        {
            let messageFont = large
                ? Fonts.system(22, weight: .semibold) : TypeScale.captionStrong
            Draw.text(
                ctx,
                truncate(message, font: messageFont,
                         maxW: CGFloat(card.innerWidth)),
                x: card.left, y: bodyY,
                font: messageFont, color: Color.redText)
            bodyY += large ? 36 : 26
        }

        let output = snapshot.output.isEmpty
            ? (snapshot.state == .running
                ? language.text(.runningEllipsis)
                : language.text(.noOutput))
            : snapshot.output
        let availableHeight = max(card.bottom - bodyY, 1)
        let textLayout = CustomScriptTypography.layout(
            output: output,
            mode: fontMode,
            maxWidth: CGFloat(card.innerWidth),
            availableHeight: availableHeight,
            scale: large ? 1.6 : 1)
        let outputFont = Fonts.mono(textLayout.fontSize)
        bodyY += textLayout.topInset
        for (index, line) in textLayout.lines.enumerated() {
            let lineY = bodyY + index * textLayout.lineHeight
            if textLayout.centered {
                Draw.centeredText(
                    ctx, line, cx: card.centerX, y: lineY,
                    font: outputFont, color: Color.textW)
            } else {
                Draw.text(
                    ctx, line, x: card.left, y: lineY,
                    font: outputFont, color: Color.textW)
            }
        }
    }

    /// "刚刚", "5 分钟前", "3 小时前". Nothing finer than a minute: a count of
    /// seconds would be the only thing on the panel that changes every
    /// second, and the content layer would be redrawn for it alone.
    func ageText(since date: Date, now: Date, language: AppLanguage) -> String {
        let age = max(0, Int(now.timeIntervalSince(date)))
        if age < 60 { return language.text(.now) }
        if age < 3600 {
            return AppLocalization.format(.minutesAgo, language: language, age / 60)
        }
        if age < 86400 {
            return AppLocalization.format(.hoursAgo, language: language, age / 3600)
        }
        return AppLocalization.format(.daysAgo, language: language, age / 86400)
    }

    // MARK: - Clock

    /// Where everything on the clock card goes, for the card's two sizes and
    /// the options that change what is on it. The content layer (time, date,
    /// readings), the motion layer (rotor, seconds) and the dirty-rectangle
    /// bookkeeping all read it from here, so the three cannot disagree.
    struct ClockLayout {
        let card: CardFrame
        let timeFont: NSFont
        let timeY: Int
        /// Left edge of the hours and minutes when seconds follow them; nil
        /// when the time is centred on the card.
        let timeX: Int?
        let secondsFont: NSFont
        let secondsX: Int
        let secondsY: Int
        let dateFont: NSFont
        let dateY: Int
        /// The readings under the date: a label in `labelFont`, its value in
        /// `valueFont`, and what qualifies a value in `detailFont`.
        let labelFont: NSFont
        let valueFont: NSFont
        let detailFont: NSFont
        let fanY: Int
        let diskY: Int
        let diskBarY: Int
        let diskBarHeight: Int
        /// The row naming the busiest process.
        let busiestY: Int
        let rotorRadius: CGFloat

        var showsSeconds: Bool { timeX != nil }

        /// Everything the seconds can touch, whatever two digits they are.
        var secondsBounds: CGRect {
            CGRect(
                x: CGFloat(secondsX) - 2, y: CGFloat(secondsY),
                width: TextMetrics.width(of: "00", font: secondsFont) + 4,
                height: (secondsFont.ascender - secondsFont.descender).rounded(.up) + 2)
        }
    }

    func clockLayout(_ layout: LayoutMode, options: DisplayOptions) -> ClockLayout {
        let card = Self.clockCard(layout)
        let large = card.isLarge

        // Hours and minutes as large as the card is wide. With seconds, a
        // size down, and the seconds follow on the same baseline at well
        // under half the size: there to be glanced at, not to compete.
        let timeFont: NSFont
        let secondsFont = Fonts.digits(large ? 60 : 28, weight: .medium)
        var timeX: Int?
        var secondsX = 0
        let timeY: Int
        if options.showSeconds {
            timeFont = Fonts.digits(large ? 140 : 64, weight: .semibold)
            let gap: CGFloat = large ? 10 : 5
            let timeWidth = TextMetrics.width(of: "00:00", font: timeFont)
            let total = timeWidth + gap
                + TextMetrics.width(of: "00", font: secondsFont)
            let left = CGFloat(card.centerX) - total / 2
            timeX = Int(left.rounded())
            secondsX = Int((left + timeWidth + gap).rounded())
            timeY = card.y + (large ? 6 : 4)
        } else {
            timeFont = Fonts.digits(large ? 168 : 82, weight: .semibold)
            timeY = card.y - (large ? 12 : 8)
        }
        let secondsY = timeY
            + Int((timeFont.ascender - secondsFont.ascender).rounded())

        if large {
            return ClockLayout(
                card: card, timeFont: timeFont, timeY: timeY, timeX: timeX,
                secondsFont: secondsFont, secondsX: secondsX, secondsY: secondsY,
                dateFont: Fonts.system(34, weight: .semibold), dateY: card.y + 178,
                labelFont: Fonts.system(24, weight: .medium),
                valueFont: Fonts.system(30, weight: .semibold),
                detailFont: Fonts.system(26, weight: .medium),
                fanY: card.y + 250,
                diskY: card.y + 306,
                diskBarY: card.y + 352,
                diskBarHeight: 16,
                busiestY: card.y + 392,
                rotorRadius: 16)
        }
        return ClockLayout(
            card: card, timeFont: timeFont, timeY: timeY, timeX: timeX,
            secondsFont: secondsFont, secondsX: secondsX, secondsY: secondsY,
            dateFont: TypeScale.title, dateY: card.y + 84,
            labelFont: TypeScale.caption,
            valueFont: Fonts.system(19, weight: .semibold),
            detailFont: Fonts.system(17, weight: .medium),
            fanY: card.y + 118,
            diskY: card.y + 150,
            diskBarY: card.y + 177,
            diskBarHeight: 10,
            busiestY: card.y + 200,
            rotorRadius: 10)
    }

    func drawClockContent(
        _ ctx: CGContext,
        fans: FanSnapshot?,
        sys: SystemSnapshot?,
        language: AppLanguage,
        layout: LayoutMode = .work,
        options: DisplayOptions = DisplayOptions(),
        now: Date
    ) {
        let clock = clockLayout(layout, options: options)
        let card = clock.card

        // Hours and minutes. Seconds, when they are wanted, belong to the
        // motion layer: this one is kept for the minute.
        let time = hourMinuteFormatter.string(from: now)
        if let timeX = clock.timeX {
            Draw.text(ctx, time, x: timeX, y: clock.timeY,
                      font: clock.timeFont, color: Color.textW)
        } else {
            Draw.centeredText(ctx, time, cx: card.centerX, y: clock.timeY,
                              font: clock.timeFont, color: Color.textW)
        }

        let dateText = language == .simplifiedChinese
            ? chineseDateFormatter.string(from: now)
            : englishDateFormatter.string(from: now).uppercased()
        Draw.centeredText(
            ctx, dateText, cx: card.centerX, y: clock.dateY,
            font: clock.dateFont, color: Color.textS)

        // Under the date, what the machine is up to: the fan, how much disk
        // is left, and which process is working it hardest. The two mascots
        // used to stand here.
        let row = fanRow(
            fans: fans, language: language, clock: clock, options: options)
        Draw.text(ctx, row.label, x: Int(row.labelX), y: clock.fanY,
                  font: clock.valueFont, color: row.color)
        let valueDrop = Int((clock.valueFont.ascender - clock.labelFont.ascender).rounded())

        // The rest of the fan's row is the process count's, for those who
        // asked for it. `fanRow` has already made room.
        if options.showProcessCount {
            Draw.textRight(
                ctx,
                Self.processCountText(sys?.processCount, language: language),
                right: card.right, y: clock.fanY + valueDrop,
                font: clock.labelFont, color: Color.textL)
        }

        // Disk: what is left, and a bar of what is used. Like a quota, it is
        // quiet until it is running out.
        Draw.text(ctx, language.text(.disk), x: card.left, y: clock.diskY + valueDrop,
                  font: clock.labelFont, color: Color.textL)
        if let sys, let free = sys.diskFreeBytes, let freePercent = sys.diskFreePercent {
            let level = Color.level(forRemaining: freePercent)
            Draw.textRight(
                ctx,
                AppLocalization.format(
                    .diskFree, language: language, Self.formatDiskBytes(free)),
                right: card.right, y: clock.diskY,
                font: clock.valueFont, color: level.text)
            Draw.bar(ctx, x: card.left, y: clock.diskBarY, w: card.innerWidth,
                     h: clock.diskBarHeight, percent: 100 - freePercent,
                     color: level.fill)
            if level == .critical { drawCriticalEdge(ctx, card: card) }
        } else {
            Draw.textRight(ctx, "N/A", right: card.right, y: clock.diskY,
                           font: clock.valueFont, color: Color.textD)
            Draw.bar(ctx, x: card.left, y: clock.diskBarY, w: card.innerWidth,
                     h: clock.diskBarHeight, percent: 0, color: Color.accent)
        }

        // The busiest process: its name, in brackets its share of a core,
        // and at the row's end the CPU power the kernel puts down to it.
        // A row with nothing to name stays empty.
        guard let top = sys?.topProcess else { return }
        let detailDrop = Int(
            (clock.valueFont.ascender - clock.detailFont.ascender).rounded())
        var nameRight = CGFloat(card.right)
        if let watts = top.watts.flatMap(Self.formatWatts) {
            let left = Draw.textRight(
                ctx, watts, right: card.right, y: clock.busiestY,
                font: clock.valueFont, color: Color.textW)
            nameRight = CGFloat(left) - (card.isLarge ? 16 : 10)
        }
        let share = String(format: "(%.0f%%)", top.cpuPercent)
        let shareGap: CGFloat = card.isLarge ? 9 : 6
        let shareWidth = TextMetrics.width(of: share, font: clock.detailFont)
        let name = truncate(
            top.name, font: clock.valueFont,
            maxW: nameRight - CGFloat(card.left) - shareGap - shareWidth)
        // Something using a fifth of a core is not working the machine hard:
        // its name steps back, so that one that is stands out.
        Draw.text(
            ctx, name, x: card.left, y: clock.busiestY, font: clock.valueFont,
            color: top.cpuPercent >= Self.busyProcessPercent ? Color.textW : Color.textS)
        Draw.text(
            ctx, share,
            x: card.left
                + Int((TextMetrics.width(of: name, font: clock.valueFont) + shareGap).rounded()),
            y: clock.busiestY + detailDrop,
            font: clock.detailFont, color: Color.textL)
    }

    /// From here up a process's name is drawn at full strength.
    static let busyProcessPercent = 20.0

    /// "31 W", "4.2 W", "0.03 W": two figures' worth, which is what the
    /// reading is good for. A process idling on the efficiency cores draws
    /// hundredths of a watt; nil below half of one, which would print as 0.
    static func formatWatts(_ watts: Double) -> String? {
        guard watts >= 0.005 else { return nil }
        if watts >= 9.95 { return String(format: "%.0f W", watts) }
        return String(format: watts >= 0.095 ? "%.1f W" : "%.2f W", watts)
    }

    /// "进程 612" / "PROCS 612".
    static func processCountText(_ count: Int?, language: AppLanguage) -> String {
        "\(language.text(.processes)) \(count.map(String.init) ?? "—")"
    }

    /// "412 GB", "1.82 TB". Decimal units, as Finder and the disk's label
    /// count them.
    static func formatDiskBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1e9
        if gb >= 1000 { return String(format: "%.2f TB", gb / 1000) }
        if gb >= 100 { return String(format: "%.0f GB", gb) }
        return String(format: "%.1f GB", gb)
    }

    /// The clock card's motion layer: the fan rotor, and the seconds when
    /// they are shown.
    ///
    /// `frameInterval` is the cadence these frames are being produced at. The
    /// rotor has four identical blades, so it looks the same every 90° — step
    /// it more than half of that between two frames and it reads as spinning
    /// backwards, exactly like a wagon wheel on film. Capping the step keeps
    /// the direction honest at every frame rate the engine runs at.
    func drawClockMotion(
        _ ctx: CGContext,
        fans: FanSnapshot?,
        language: AppLanguage,
        layout: LayoutMode = .work,
        options: DisplayOptions = DisplayOptions(),
        now: Date,
        frameInterval: Double
    ) {
        let clock = clockLayout(layout, options: options)
        if let rotor = rotorPose(
            fans: fans, language: language, clock: clock,
            t: now.timeIntervalSince1970, frameInterval: frameInterval)
        {
            drawFanRotor(
                ctx,
                center: rotor.center,
                radius: rotor.radius,
                angle: rotor.angle,
                color: rotor.color,
                available: true)
        }
        if clock.showsSeconds {
            Draw.text(
                ctx, String(format: "%02d", clockSecond(now)),
                x: clock.secondsX, y: clock.secondsY,
                font: clock.secondsFont, color: Color.textL)
        }
    }

    /// The second of the minute at `now`, in the clock's own time zone.
    func clockSecond(_ now: Date) -> Int {
        Calendar.current.component(.second, from: now)
    }

    /// The rotor as drawn at an instant, or nil when the card shows no rotor.
    struct RotorPose: Equatable {
        let center: CGPoint
        let radius: CGFloat
        let angle: CGFloat
        let color: CGColor
    }

    func rotorPose(
        fans: FanSnapshot?,
        language: AppLanguage,
        clock: ClockLayout,
        t: TimeInterval,
        frameInterval: Double
    ) -> RotorPose? {
        let row = fanRow(fans: fans, language: language, clock: clock)
        guard row.showRotor else { return nil }
        let turnsPerSecond = min(
            row.turnsPerSecond,
            MotionTiming.maxRotorStepTurns / max(frameInterval, 0.001))
        return RotorPose(
            center: row.rotorCenter,
            radius: clock.rotorRadius,
            angle: CGFloat(t * turnsPerSecond * 2 * .pi),
            color: row.rotorColor)
    }

    /// The ring is stroked 2 pt outside the blades with a 1.4 pt line.
    func rotorBounds(_ pose: RotorPose) -> CGRect {
        let reach = pose.radius + 4
        return CGRect(
            x: pose.center.x - reach, y: pose.center.y - reach,
            width: reach * 2, height: reach * 2)
    }

    /// Where the fan row's pieces go. Shared by the content layer (the RPM
    /// text) and the motion layer (the rotor) so the two always agree.
    struct FanRow {
        let label: String
        let color: CGColor
        let rotorColor: CGColor
        let showRotor: Bool
        let turnsPerSecond: Double
        let labelX: CGFloat
        let rotorCenter: CGPoint
    }

    func fanRow(
        fans: FanSnapshot?, language: AppLanguage, clock: ClockLayout,
        options: DisplayOptions = DisplayOptions()
    ) -> FanRow {
        let card = clock.card
        let footprint = clock.rotorRadius * 2 + 6

        var label: String
        var color = Color.textD
        var rotorColor = Color.textD
        var turnsPerSecond = 0.0
        var showRotor = false
        if let fans, fans.available {
            if fans.fans.isEmpty {
                label = language.text(.fanless)
            } else {
                let fan = fans.fans[0]
                let count = fans.fans.count > 1 ? " ×\(fans.fans.count)" : ""
                label = String(format: "%.0f RPM", fan.currentRPM) + count
                // With the process count on the same row, a reading too long
                // to leave it room gives up its unit: the rotor beside it
                // says what the number is.
                if options.showProcessCount {
                    let reserved = TextMetrics.width(
                        of: Self.processCountText(8_888, language: language),
                        font: clock.labelFont) + 12
                    let room = CGFloat(card.innerWidth) - footprint - 7 - reserved
                    if TextMetrics.width(of: label, font: clock.valueFont) > room {
                        label = String(format: "%.0f", fan.currentRPM) + count
                    }
                }
                let level = Color.level(
                    forPercent: fan.percentOfMax ?? min(fan.currentRPM / 60, 100))
                color = level.text
                rotorColor = level.fill
                let normalized = fan.percentOfMax.map { $0 / 100 }
                    ?? min(max(fan.currentRPM / 6_000, 0), 1)
                // A stopped fan — a MacBook Pro at rest — is drawn stopped.
                // It used to creep round at the minimum speed regardless.
                turnsPerSecond = fans.isSpinning ? 0.18 + normalized * 1.45 : 0
                showRotor = true
            }
        } else {
            label = language.text(.fanUnavailable)
        }

        // The rotor stands at the card's left edge and the reading follows
        // it. Nothing is centred on the row's width, so the rotor does not
        // shift when a digit changes.
        let lineHeight = clock.valueFont.ascender - clock.valueFont.descender
        return FanRow(
            label: label, color: color, rotorColor: rotorColor,
            showRotor: showRotor, turnsPerSecond: turnsPerSecond,
            labelX: CGFloat(card.left) + (showRotor ? footprint + 7 : 0),
            rotorCenter: CGPoint(
                x: CGFloat(card.left) + footprint / 2,
                y: CGFloat(clock.fanY) + (lineHeight / 2).rounded()))
    }

    func drawFanRotor(
        _ ctx: CGContext,
        center: CGPoint,
        radius: CGFloat,
        angle: CGFloat,
        color: CGColor,
        available: Bool
    ) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        ctx.setFillColor(color.copy(alpha: 0.88) ?? color)
        for index in 0..<4 {
            ctx.saveGState()
            ctx.rotate(by: CGFloat(index) * .pi / 2)
            let blade = CGMutablePath()
            blade.move(to: CGPoint(x: 2, y: -2))
            blade.addCurve(
                to: CGPoint(x: radius, y: -1),
                control1: CGPoint(x: radius * 0.42, y: -radius * 0.62),
                control2: CGPoint(x: radius * 0.96, y: -radius * 0.48))
            blade.addCurve(
                to: CGPoint(x: 2, y: 2),
                control1: CGPoint(x: radius * 0.86, y: radius * 0.25),
                control2: CGPoint(x: radius * 0.30, y: radius * 0.30))
            blade.closeSubpath()
            ctx.addPath(blade)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.setFillColor(Color.panelBG)
        ctx.fillEllipse(in: CGRect(x: -3, y: -3, width: 6, height: 6))
        ctx.setStrokeColor(color)
        ctx.setLineWidth(1.4)
        ctx.strokeEllipse(in: CGRect(
            x: -radius - 2, y: -radius - 2,
            width: (radius + 2) * 2, height: (radius + 2) * 2))
        if !available {
            ctx.move(to: CGPoint(x: -radius, y: radius))
            ctx.addLine(to: CGPoint(x: radius, y: -radius))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// One labelled bar of a card's detail strip: the label and its value on
    /// one line, the bar under them.
    func drawLabeledMiniBar(_ ctx: CGContext, label: String, value: Double,
                            x: Int, y: Int, w: Int) {
        Draw.text(ctx, label, x: x, y: y + Self.stripTextY,
                  font: TypeScale.caption, color: Color.textL)
        Draw.textRight(ctx, String(format: "%.0f%%", value), right: x + w,
                       y: y + Self.stripTextY,
                       font: TypeScale.captionStrong, color: Color.textS)
        Draw.bar(ctx, x: x, y: y + Self.stripBarY, w: w, h: 10, percent: value,
                 color: Color.level(forPercent: value).fill)
    }

    /// One bar per core, efficiency cores first.
    ///
    /// Told apart by colour alone — performance cores in the accent,
    /// efficiency cores in its quieter neighbour — and never by load: the
    /// bars used to turn amber at 50% and red at 75%, so hue meant core type
    /// on the left of the strip and load on the right. Height is the load.
    func drawCoreStrip(_ ctx: CGContext, values: [Double], pCoreCount: Int,
                               x: Int, y: Int, w: Int, h: Int) {
        guard !values.isEmpty else { return }
        let pCount = min(max(pCoreCount, 0), values.count)
        let eCount = values.count - pCount
        let reordered = Array(values[pCount...]) + Array(values[..<pCount])
        let gap: CGFloat = values.count > 16 ? 2 : 3
        let barWidth = max(
            2, (CGFloat(w) - gap * CGFloat(values.count - 1)) / CGFloat(values.count))

        for (index, value) in reordered.enumerated() {
            let bx = CGFloat(x) + CGFloat(index) * (barWidth + gap)
            let background = CGRect(x: bx, y: CGFloat(y), width: barWidth, height: CGFloat(h))
            ctx.setFillColor(Color.barBG)
            ctx.addPath(CGPath(
                roundedRect: background, cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.fillPath()

            let fillHeight = max(3, CGFloat(h) * CGFloat(min(max(value, 0), 100) / 100))
            let fillRect = CGRect(
                x: bx, y: CGFloat(y + h) - fillHeight,
                width: barWidth, height: fillHeight)
            ctx.setFillColor(index < eCount ? Color.accentSoft : Color.accent)
            ctx.addPath(CGPath(
                roundedRect: fillRect, cornerWidth: min(3, fillHeight / 2),
                cornerHeight: min(3, fillHeight / 2), transform: nil))
            ctx.fillPath()
        }
    }

    /// Segments laid end to end from the left of a track `total` long; what
    /// they do not cover stays the colour of the track.
    func drawStackedBar(_ ctx: CGContext, values: [Double], colors: [CGColor],
                        total: Double, x: Int, y: Int, w: Int, h: Int) {
        let rect = CGRect(x: x, y: y, width: w, height: h)
        let path = CGPath(
            roundedRect: rect, cornerWidth: CGFloat(h) / 2,
            cornerHeight: CGFloat(h) / 2, transform: nil)
        ctx.setFillColor(Color.barBG)
        ctx.addPath(path)
        ctx.fillPath()
        let scale = max(total, values.reduce(0, +))
        guard scale > 0 else { return }

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        var cursor = CGFloat(x)
        for (index, value) in values.enumerated() where index < colors.count {
            let segmentWidth = CGFloat(value / scale) * CGFloat(w)
            ctx.setFillColor(colors[index])
            ctx.fill(CGRect(x: cursor, y: CGFloat(y), width: segmentWidth, height: CGFloat(h)))
            cursor += segmentWidth
        }
        ctx.restoreGState()
    }
}
