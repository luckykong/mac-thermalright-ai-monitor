// MonitorRenderer.swift — System telemetry + AI agents dashboard
//
// Left: three columns in two rows — CPU, GPU, MEMORY over NETWORK, CUSTOM,
// CLOCK. Right: one card per AI agent, each showing what the agent is doing
// (top), what it last said (middle) and today's token usage + quota
// (bottom), sourced from local session transcripts.

import AppKit
import CoreGraphics
import Foundation

final class MonitorRenderer: FrameRenderer, @unchecked Sendable {

    private let collector = SystemMetricsCollector()
    private let agentCollector = AgentUsageCollector()
    private let scriptRunner = CustomScriptRunner()

    // Background metrics collection — decoupled from frame loop for consistent refresh
    private let metricsQueue = DispatchQueue(label: "com.thermalvision.metrics")
    private var metricsRunning = false
    private var metricsGeneration: UInt64 = 0
    private let lock = NSLock()

    // Cached snapshots (written by metricsQueue, read by render thread)
    private var _cpu: CPUSnapshot?
    private var _mem: MemorySnapshot?
    private var _gpu: GPUSnapshot?
    private var _network: NetworkSnapshot?
    private var _fans: FanSnapshot?
    private var _temp: TemperatureSnapshot?
    private var _agents: AgentsSnapshot?
    private var _sys: SystemSnapshot?
    private var _networkRxHistory: [Double] = []
    private var _networkTxHistory: [Double] = []
    let networkGraphBars = 60
    private var performanceMode: PerformanceMode = .balanced
    private var customScriptConfiguration = CustomScriptConfiguration.disabled
    private var customScriptFontMode: CustomScriptFontMode = .automatic
    private var language: AppLanguage = .simplifiedChinese
    private var displayOptions = DisplayOptions()

    /// Bumped, under `lock`, every time a snapshot or a setting that changes
    /// what the dashboard says is stored. `render()` compares it to decide
    /// whether the cached content layer is still the truth.
    private var _generation: UInt64 = 0

    // Reusable CGContext — avoids allocating 3.6MB every frame (prevents CG raster data leak)
    private var reusableCtx: CGContext?

    // Layer caches, touched only inside render() (serialised by renderMutex).
    // See "Layered rendering" below for what goes where.
    private var backdropImage: CGImage?
    private var contentCtx: CGContext?
    private var contentImage: CGImage?
    private var contentKey: ContentKey?

    // What the frame context currently shows, so the next frame can repaint
    // only what moved. See "Incremental frames".
    private var frameSignature: MotionSignature?
    private var frameContentRender = 0
    private var frameSerial: UInt64 = 0
    /// The frame the preview window was last handed, and when the preview
    /// last rendered one itself. Both guarded by `renderMutex`.
    private var previewSerial: UInt64 = 0
    private var previewRenderedAt: Date?

    let englishDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEE · MMM d"
        return formatter
    }()

    let chineseDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "M月d日 EEE"
        return formatter
    }()

    let hourMinuteFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    // Test mode (--test-flash): force both columns into the flashing state until
    // this deadline, to preview the alert visuals without waiting for a real event
    private var testFlashUntil: Date?

    func enableTestFlash(seconds: TimeInterval) {
        testFlashUntil = Date().addingTimeInterval(seconds)
        log("[Metrics] Test flash enabled for \(Int(seconds))s")
    }

    private func withAttention(_ u: AgentUsage) -> AgentUsage {
        AgentUsage(available: u.available,
                   todayInputTokens: u.todayInputTokens,
                   todayOutputTokens: u.todayOutputTokens,
                   secondsSinceActive: u.secondsSinceActive,
                   project: u.project, activity: u.activity,
                   quotaWindows: u.quotaWindows,
                   needsAttention: true, isWaiting: true,
                   countsCachedTokens: u.countsCachedTokens,
                   otherSessions: u.otherSessions,
                   otherSessionsWaiting: u.otherSessionsWaiting)
    }

    func configure(
        performanceMode: PerformanceMode,
        customScript: CustomScriptConfiguration,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode = .automatic,
        countCachedTokens: Bool = true,
        displayOptions: DisplayOptions = DisplayOptions()
    ) {
        // The collector keeps both halves of every token count, so this lands on
        // the next metrics tick without a rescan and needs no cache invalidation.
        agentCollector.countsCachedTokens = countCachedTokens
        lock.lock()
        self.performanceMode = performanceMode
        self.language = language
        self.customScriptFontMode = customScriptFontMode
        self.displayOptions = displayOptions
        _generation &+= 1
        let scriptChanged = customScript != customScriptConfiguration
        customScriptConfiguration = customScript
        let running = metricsRunning
        lock.unlock()
        if running, scriptChanged {
            scriptRunner.update(configuration: customScript)
        }
    }

    func runCustomScriptNow() {
        scriptRunner.runNow()
    }

    func customScriptSnapshot() -> CustomScriptSnapshot {
        scriptRunner.currentSnapshot()
    }

    /// Start background metrics collection. Call before first render().
    /// Primes all metrics synchronously, then starts async collection loop.
    /// Safe to call multiple times — returns immediately if already running.
    func startMetrics() {
        lock.lock()
        guard !metricsRunning else { lock.unlock(); return }
        metricsRunning = true
        metricsGeneration &+= 1
        let generation = metricsGeneration
        let scriptConfiguration = customScriptConfiguration
        lock.unlock()
        log("[Metrics] Starting collection...")
        scriptRunner.start(configuration: scriptConfiguration)
        // The caller is usually the work item that goes on to run the frame
        // loop, and that item's own pool is not drained while it lives. Left
        // to it, every block this first scan read from today's transcripts —
        // a hundred megabytes on a busy day — stayed allocated until quit.
        autoreleasepool {
            // First pass primes all counters; CPU/network deltas will be zero.
            let cpu0 = collector.collectCPU()
            let mem = collector.collectMemory()
            let gpu = collector.collectGPU()
            let network0 = collector.collectNetwork()
            let fans = collector.collectFans()
            let temp = collector.collectTemperature()
            let agents = agentCollector.collect()
            let sys = collector.collectSystem()
            lock.lock()
            _cpu = cpu0; _mem = mem; _gpu = gpu; _network = network0; _fans = fans
            _temp = temp; _agents = agents; _sys = sys
            appendNetworkHistoryLocked(network0)
            _generation &+= 1
            lock.unlock()

            // Second pass gets real CPU and network deltas.
            Thread.sleep(forTimeInterval: 0.3)
            let cpu1 = collector.collectCPU()
            let network1 = collector.collectNetwork()
            lock.lock()
            _cpu = cpu1; _network = network1
            appendNetworkHistoryLocked(network1)
            _generation &+= 1
            lock.unlock()
        }

        // Start async collection loop
        metricsQueue.async { [weak self] in
            self?.metricsLoop(generation: generation)
        }
    }

    func stopMetrics() {
        log("[Metrics] Stopping collection")
        lock.lock()
        metricsRunning = false
        metricsGeneration &+= 1
        lock.unlock()
        scriptRunner.stop()
    }

    /// How long the frame loop should wait before the next frame, given what
    /// is on screen right now. See `FrameCadence`.
    func preferredFrameInterval() -> Double {
        lock.lock()
        let mode = performanceMode
        let options = displayOptions
        let cadence = FrameCadence.of(agents: _agents, fans: _fans)
        lock.unlock()
        return Self.frameInterval(
            mode: mode, cadence: demoMode ? .active : cadence, options: options)
    }

    /// The interval a cadence asks for — or a second, if that is shorter and
    /// the clock is showing seconds. Frames a second or more apart are sent
    /// on the second (see `FramePacer`), so the digits turn over on time.
    static func frameInterval(
        mode: PerformanceMode, cadence: FrameCadence, options: DisplayOptions
    ) -> Double {
        let interval = mode.frameInterval(for: cadence)
        return options.showSeconds ? min(interval, 1) : interval
    }

    /// Which arrangement `agents` calls for. See `LayoutMode`.
    static func layoutMode(
        for agents: AgentsSnapshot, options: DisplayOptions
    ) -> LayoutMode {
        options.ambientWhenIdle && agents.isDormant ? .ambient : .work
    }

    private func metricsLoop(generation: UInt64) {
        log("[Metrics] Loop started on metricsQueue")
        var lastSlow = Date.distantPast
        var lastAgents = Date.distantPast
        while true {
            lock.lock()
            let running = metricsRunning && metricsGeneration == generation
            let mode = performanceMode
            lock.unlock()
            guard running else { break }

            // This loop is one long-lived GCD work item. Without an explicit pool,
            // Foundation bridge objects created while scanning JSONL transcripts
            // never reached the queue's work-item drain and accumulated indefinitely.
            autoreleasepool {
                // Fast metrics every tick
                let cpu = collector.collectCPU()
                let mem = collector.collectMemory()
                let network = collector.collectNetwork()
                lock.lock()
                _cpu = cpu; _mem = mem; _network = network
                appendNetworkHistoryLocked(network)
                _generation &+= 1
                lock.unlock()

                let now = Date()
                if now.timeIntervalSince(lastSlow) >= mode.slowMetricsInterval {
                    let gpu = collector.collectGPU()
                    let temp = collector.collectTemperature()
                    let fans = collector.collectFans()
                    let sys = collector.collectSystem()
                    lock.lock()
                    _gpu = gpu; _temp = temp; _fans = fans
                    _sys = sys
                    _generation &+= 1
                    lock.unlock()
                    lastSlow = now
                }
                if now.timeIntervalSince(lastAgents) >= mode.agentMetricsInterval {
                    let agents = agentCollector.collect()
                    lock.lock()
                    _agents = agents
                    _generation &+= 1
                    lock.unlock()
                    lastAgents = now
                }
            }

            Thread.sleep(forTimeInterval: mode.fastMetricsInterval)
        }
        log("[Metrics] Loop exited (metricsRunning=false)")
    }

    /// Caller must hold `lock`.
    private func appendNetworkHistoryLocked(_ network: NetworkSnapshot) {
        guard network.available else { return }
        _networkRxHistory.append(max(network.rxBytesPerSec, 0))
        _networkTxHistory.append(max(network.txBytesPerSec, 0))
        let historyLimit = max(
            1, Int(ceil(30 / performanceMode.fastMetricsInterval)))
        if _networkRxHistory.count > historyLimit {
            _networkRxHistory.removeFirst(_networkRxHistory.count - historyLimit)
        }
        if _networkTxHistory.count > historyLimit {
            _networkTxHistory.removeFirst(_networkTxHistory.count - historyLimit)
        }
    }

    // Showcase mode drives the display with deterministic sample data for documentation.
    // Set before render(); the frame loop keeps its normal
    // memory-safe path (reusable context + autoreleasepool) and animations stay live.
    var demoMode = false
    /// Preserve real system metrics while replacing local project names, messages,
    /// token totals and quota in a screenshot intended for public documentation.
    var redactAgentDetails = false

    struct DashboardData {
        let cpu: CPUSnapshot
        let mem: MemorySnapshot
        let gpu: GPUSnapshot?
        let network: NetworkSnapshot?
        let fans: FanSnapshot?
        let temp: TemperatureSnapshot
        let sys: SystemSnapshot?
        let agents: AgentsSnapshot
        let script: CustomScriptSnapshot
        let rxHistory: [Double]
        let txHistory: [Double]
        let networkSampleInterval: Double
    }


    // MARK: - Layered rendering
    //
    // A frame is four slices, bottom to top:
    //
    //   backdrop  gradient + the eight cards. Never changes.
    //   tints     the two agent cards' wash and edge, which breathe and blink.
    //   content   every label, number, gauge and chart. Changes when a metrics
    //             snapshot lands or the wall clock reaches a new minute, and
    //             is by far the most expensive slice: some 80 text runs, each
    //             a round trip through AppKit's string drawing.
    //   motion    the fan rotor, and the clock's seconds when shown.
    //
    // Drawn in that order into one context they are the dashboard; that is
    // `drawFlat`, and it is what the old renderer did for every single frame.
    // At 2–4 fps nobody minded. At a film cadence it meant re-laying-out all
    // that unchanged text 24 times a second to move one sprite.
    //
    // `render()` therefore keeps the backdrop and the content as cached
    // images and only draws tints and motion fresh, so an animation frame
    // costs two blits and a handful of paths. Compositing is associative, so
    // the result is the flat render to within 8-bit rounding — a test holds
    // the two paths to that.

    /// Everything the cached content layer depends on besides the data
    /// generation. Minutes, because the clock, "5 分钟前" and the quota
    /// countdowns move with the wall clock rather than with a snapshot, and
    /// none of them is drawn finer than that. It was seconds while the clock
    /// showed them, which redrew every label on the panel once a second to
    /// move two digits.
    private struct ContentKey: Equatable {
        let generation: UInt64
        let minute: Int
        let script: CustomScriptSnapshot
        let language: AppLanguage
        let fontMode: CustomScriptFontMode
        let redacted: Bool
        let flashing: Bool
        let options: DisplayOptions
    }

    private static func makeContext() -> CGContext? {
        CGContext(
            data: nil, width: Layout.width, height: Layout.height,
            bitsPerComponent: 8, bytesPerRow: Layout.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Runs `body` with the y-down coordinate system all the drawing code is
    /// written against. Cached layers are blitted *outside* this, in the
    /// context's native orientation, which is the orientation `makeImage()`
    /// captured them in.
    private func flipped(_ ctx: CGContext, _ body: () -> Void) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(Layout.height))
        ctx.scaleBy(x: 1, y: -1)
        body()
        ctx.restoreGState()
    }

    func drawBackdrop(_ ctx: CGContext) {
        Draw.gradientBackground(ctx)
        for column in 0..<3 {
            Draw.card(ctx, rect: Self.topCard(column).rect)
            Draw.card(ctx, rect: Self.bottomCard(column).rect)
        }
        for column in 0..<2 {
            Draw.card(ctx, rect: Layout.agentCardRect(column))
        }
    }

    func drawTints(
        _ ctx: CGContext, data: DashboardData, layout: LayoutMode, now: Date
    ) {
        drawAgentTints(
            ctx, agents: data.agents, layout: layout,
            t: now.timeIntervalSince1970)
    }

    func drawContent(
        _ ctx: CGContext,
        data: DashboardData,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode,
        layout: LayoutMode = .work,
        options: DisplayOptions = DisplayOptions(),
        now: Date
    ) {
        // This layer is kept for the rest of the wall-clock minute it was
        // drawn in, so it must not depend on where inside that minute the
        // first frame happened to fall — a countdown would otherwise read
        // "2 h" or "1 h" depending on which frame drew it.
        let now = Date(
            timeIntervalSince1970:
                (now.timeIntervalSince1970 / 60).rounded(.down) * 60)
        drawCPUContent(
            ctx, cpu: data.cpu, temp: data.temp, sys: data.sys, language: language)
        drawGPUContent(ctx, gpu: data.gpu, temp: data.temp, language: language)
        drawMemoryContent(ctx, mem: data.mem, language: language)
        drawNetworkContent(
            ctx, network: data.network,
            rxHistory: data.rxHistory, txHistory: data.txHistory,
            sampleInterval: data.networkSampleInterval,
            language: language)
        drawCustomScriptContent(
            ctx,
            snapshot: data.script,
            language: language,
            fontMode: customScriptFontMode,
            layout: layout,
            now: now)
        drawClockContent(
            ctx, fans: data.fans, sys: data.sys, language: language,
            layout: layout, options: options, now: now)
        drawAgentsContent(
            ctx, agents: data.agents, language: language, layout: layout, now: now)
    }

    func drawMotion(
        _ ctx: CGContext,
        data: DashboardData,
        language: AppLanguage,
        layout: LayoutMode = .work,
        options: DisplayOptions = DisplayOptions(),
        now: Date,
        frameInterval: Double
    ) {
        drawClockMotion(
            ctx, fans: data.fans, language: language,
            layout: layout, options: options,
            now: now, frameInterval: frameInterval)
    }

    /// The whole dashboard in one pass. The reference the layered path is
    /// checked against, and what one-off renders (`--snapshot`) use.
    func drawFlat(
        _ ctx: CGContext,
        data: DashboardData,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode,
        options: DisplayOptions = DisplayOptions(),
        now: Date,
        frameInterval: Double
    ) {
        let layout = Self.layoutMode(for: data.agents, options: options)
        flipped(ctx) {
            drawBackdrop(ctx)
            drawTints(ctx, data: data, layout: layout, now: now)
            drawContent(
                ctx, data: data, language: language,
                customScriptFontMode: customScriptFontMode,
                layout: layout, options: options, now: now)
            drawMotion(
                ctx, data: data, language: language,
                layout: layout, options: options, now: now,
                frameInterval: frameInterval)
        }
    }

    /// One flat frame of `data` in a fresh context.
    func renderFlat(
        data: DashboardData,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode = .automatic,
        options: DisplayOptions = DisplayOptions(),
        now: Date = Date(),
        frameInterval: Double = MotionTiming.cinemaInterval
    ) -> CGImage? {
        guard let ctx = Self.makeContext() else { return nil }
        drawFlat(
            ctx, data: data, language: language,
            customScriptFontMode: customScriptFontMode, options: options,
            now: now, frameInterval: frameInterval)
        return ctx.makeImage()
    }

    // MARK: - Incremental frames
    //
    // Layering makes a frame cheap to *draw*. It is still 3.6 MB to copy, and
    // then 3.6 MB more for each pass the encoder makes over it — and at an
    // animation cadence nearly all of it is the picture that was already
    // there. So when the content layer has not changed since the last frame,
    // only the rectangles something moved in are recomposited, and the encoder
    // is told which they were.
    //
    // A rectangle is dirty when what would be drawn in it differs from what
    // was drawn last time, decided from the same poses the drawing code uses:
    //
    //   a tint       when it moved: the card's four edge strips while only
    //                the edge breathes, the whole card when the wash under
    //                the text changes too (blinking, a change of state).
    //   the rotor    when its angle or colour moved.
    //   the seconds  when the second turned over, if they are shown.
    //
    // Anything else changing means a new content layer, which repaints the
    // whole frame. With nothing moving, a frame is no rectangles at all.

    /// What the motion and tint layers look like at an instant.
    private struct MotionSignature: Equatable {
        let layout: LayoutMode
        let tints: [TintStyle]
        let rotor: RotorPose?
        /// The second the clock shows; nil when it shows none.
        let second: Int?
    }

    private func motionSignature(
        data: DashboardData,
        language: AppLanguage,
        layout: LayoutMode,
        options: DisplayOptions,
        now: Date,
        frameInterval: Double
    ) -> MotionSignature {
        let t = now.timeIntervalSince1970
        let clock = clockLayout(layout, options: options)
        return MotionSignature(
            layout: layout,
            tints: agentTintStyles(agents: data.agents, t: t),
            rotor: rotorPose(
                fans: data.fans, language: language, clock: clock, t: t,
                frameInterval: frameInterval),
            second: clock.showsSeconds ? clockSecond(now) : nil)
    }

    /// The rectangles that differ between two signatures, snapped to whole
    /// pixels inside the frame.
    private func dirtyRects(
        from previous: MotionSignature,
        to current: MotionSignature,
        options: DisplayOptions
    ) -> [CGRect] {
        let layout = current.layout
        var rects: [CGRect] = []
        for index in current.tints.indices {
            guard index < previous.tints.count else {
                rects.append(agentTintBounds(column: index, layout: layout))
                continue
            }
            let (now, before) = (current.tints[index], previous.tints[index])
            guard now != before else { continue }
            if now.differsOnlyInEdge(from: before) {
                rects.append(contentsOf: agentTintEdgeRects(column: index, layout: layout))
            } else {
                rects.append(agentTintBounds(column: index, layout: layout))
            }
        }
        if current.rotor != previous.rotor {
            for pose in [current.rotor, previous.rotor] {
                if let pose { rects.append(rotorBounds(pose)) }
            }
        }
        if current.second != previous.second {
            rects.append(clockLayout(layout, options: options).secondsBounds)
        }
        let frame = CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height)
        return rects
            .map { $0.integral.intersection(frame) }
            .filter { !$0.isNull && !$0.isEmpty }
    }

    /// The backdrop, drawn until two consecutive attempts agree byte for byte.
    ///
    /// Core Graphics occasionally paints a translucent fill or stroke in the
    /// wrong colour when another thread is drawing into a different context at
    /// the same instant — reproducible in forty lines with no code from this
    /// project, a few times per ten thousand renders under load. The main
    /// thread draws AppKit UI while this runs, so it can happen here. Everywhere
    /// else a wrong line lasts until the next redraw, a second at most; this
    /// image is kept for the life of the process, so it is the one place worth
    /// checking. Agreeing twice by accident would take the same glitch twice.
    private func makeBackdropImage() -> CGImage? {
        guard let ctx = Self.makeContext(), let raw = ctx.data else { return nil }
        let byteCount = ctx.bytesPerRow * ctx.height
        var previous: [UInt8]?
        for _ in 0..<4 {
            flipped(ctx) { drawBackdrop(ctx) }
            let bytes = Array(UnsafeBufferPointer(
                start: raw.assumingMemoryBound(to: UInt8.self), count: byteCount))
            if bytes == previous { break }
            previous = bytes
        }
        return ctx.makeImage()
    }

    /// Compose one frame of `data` into the frame context, reusing the cached
    /// backdrop and — when `key` matches the last call — the cached content.
    /// Passing `key: nil` redraws the content unconditionally.
    ///
    /// Returns which part of the frame context changed, or nil on failure.
    /// Caller must hold `renderMutex`.
    private func compose(
        data: DashboardData,
        key: ContentKey?,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode,
        options: DisplayOptions = DisplayOptions(),
        now: Date,
        frameInterval: Double
    ) -> DirtyRegion? {
        let full = CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height)
        // Which of the two arrangements this frame is in follows from the
        // data, like everything else in it. Changing arrangement is new
        // data, so a new content layer, so a whole frame.
        let layout = Self.layoutMode(for: data.agents, options: options)

        if backdropImage == nil { backdropImage = makeBackdropImage() }

        if contentImage == nil || key == nil || key != contentKey {
            if contentCtx == nil { contentCtx = Self.makeContext() }
            guard let ctx = contentCtx else { return nil }
            ctx.clear(full)
            flipped(ctx) {
                drawContent(
                    ctx, data: data, language: language,
                    customScriptFontMode: customScriptFontMode,
                    layout: layout, options: options, now: now)
            }
            contentImage = ctx.makeImage()
            contentKey = key
            contentRenderCount += 1
        }

        // Reuse CGContext to prevent CG raster data memory growth
        let isNewContext = reusableCtx == nil
        if isNewContext { reusableCtx = Self.makeContext() }
        guard let ctx = reusableCtx,
              let backdrop = backdropImage,
              let content = contentImage
        else { return nil }

        let signature = motionSignature(
            data: data, language: language, layout: layout, options: options,
            now: now, frameInterval: frameInterval)
        var region = DirtyRegion.everything
        if !isNewContext,
           frameContentRender == contentRenderCount,
           let previous = frameSignature,
           previous.layout == signature.layout
        {
            region = .rects(dirtyRects(
                from: previous, to: signature, options: options))
        }

        frameSignature = signature
        frameContentRender = contentRenderCount
        frameSerial &+= 1
        // Nothing moved: the frame context already holds this frame. It
        // still counts as one — the encoder is owed a serial without a gap.
        if case .rects(let rects) = region, rects.isEmpty { return region }

        ctx.saveGState()
        if case .rects(let rects) = region {
            // The context's native space is y-up; the rects are y-down.
            ctx.clip(to: rects.map {
                CGRect(
                    x: $0.minX, y: CGFloat(Layout.height) - $0.maxY,
                    width: $0.width, height: $0.height)
            })
        }
        // The backdrop is opaque and covers the frame, so copying it is also
        // what clears whatever was there before.
        ctx.saveGState()
        ctx.setBlendMode(.copy)
        ctx.draw(backdrop, in: full)
        ctx.restoreGState()
        flipped(ctx) { drawTints(ctx, data: data, layout: layout, now: now) }
        ctx.draw(content, in: full)
        flipped(ctx) {
            drawMotion(
                ctx, data: data, language: language,
                layout: layout, options: options, now: now,
                frameInterval: frameInterval)
        }
        ctx.restoreGState()
        return region
    }

    /// Test seam: one layered frame with nothing reused from earlier calls.
    func renderLayered(
        data: DashboardData,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode = .automatic,
        options: DisplayOptions = DisplayOptions(),
        now: Date = Date(),
        frameInterval: Double = MotionTiming.cinemaInterval
    ) -> CGImage? {
        renderMutex.lock()
        defer { renderMutex.unlock() }
        frameSignature = nil
        guard compose(
            data: data, key: nil, language: language,
            customScriptFontMode: customScriptFontMode, options: options,
            now: now, frameInterval: frameInterval) != nil
        else { return nil }
        return reusableCtx?.makeImage()
    }

    /// How many times the content layer has been redrawn. Test seam for the
    /// cache: animation frames inside one second must not move it.
    private(set) var contentRenderCount = 0

    /// Test seam: store `data` exactly as the metrics loop would have, so a
    /// test can drive `render(at:)` without touching SMC, the network or
    /// anybody's session transcripts.
    func ingest(_ data: DashboardData) {
        lock.lock()
        _cpu = data.cpu; _mem = data.mem; _gpu = data.gpu
        _network = data.network; _fans = data.fans; _temp = data.temp
        _sys = data.sys; _agents = data.agents
        _networkRxHistory = data.rxHistory
        _networkTxHistory = data.txHistory
        _generation &+= 1
        lock.unlock()
    }

    /// Render one demo frame with the showcase data (for --snapshot).
    func renderSimulated(coreCount: Int, scene: DemoScene = .busy) -> CGImage? {
        lock.lock()
        let renderLanguage = language
        let renderScriptFontMode = customScriptFontMode
        let options = displayOptions
        lock.unlock()
        let now = Date()
        return renderFlat(
            data: demoData(
                coreCount: coreCount, language: renderLanguage, now: now,
                scene: scene),
            language: renderLanguage,
            customScriptFontMode: renderScriptFontMode,
            options: options,
            now: now)
    }

    // Serializes render() callers — the USB frame loop and the on-Mac preview
    // window can both render around a connect/disconnect transition, and they
    // share the layer caches and reusableCtx
    private let renderMutex = NSLock()

    func render() -> CGImage? {
        render(at: Date())
    }

    /// `render()` at an explicit instant, so tests can step the clock.
    func render(at now: Date) -> CGImage? {
        renderMutex.lock()
        defer { renderMutex.unlock() }
        guard composeCurrent(at: now) != nil else { return nil }
        return reusableCtx?.makeImage()
    }

    /// Compose the next frame and hand it to `consume` without copying it.
    ///
    /// This is the frame loop's path. `render()` snapshots the frame context
    /// into a CGImage, which costs a copy of every page the *next* frame then
    /// touches; the loop has no use for an image, only for the bytes that
    /// changed. `consume` runs under the render lock, so the context it is
    /// given cannot move underneath it.
    func renderFrame<T>(
        at now: Date = Date(),
        _ consume: (RenderedFrame) -> T
    ) -> T? {
        renderMutex.lock()
        defer { renderMutex.unlock() }
        guard let dirty = composeCurrent(at: now), let ctx = reusableCtx else {
            return nil
        }
        return consume(RenderedFrame(context: ctx, dirty: dirty, serial: frameSerial))
    }

    /// The most recently composed frame.
    func latestImage() -> CGImage? {
        renderMutex.lock()
        defer { renderMutex.unlock() }
        guard frameSerial > 0 else { return nil }
        return reusableCtx?.makeImage()
    }

    // The preview window polls on a timer at the animation rate, which is now
    // 24 Hz. Most of the time the dashboard is ticking once a second, so both
    // entry points below answer nil when there is nothing new to show rather
    // than copy 3.7 MB into a fresh image twenty-three times for nothing.

    /// The most recently composed frame, unless the preview already has it.
    func latestImageForPreview() -> CGImage? {
        renderMutex.lock()
        defer { renderMutex.unlock() }
        guard frameSerial != previewSerial else { return nil }
        previewSerial = frameSerial
        return reusableCtx?.makeImage()
    }

    /// A frame for the preview window while the LCD is disconnected and it is
    /// the only thing rendering — no more often than the dashboard's own
    /// cadence asks for.
    func renderForPreview(at now: Date = Date()) -> CGImage? {
        let interval = preferredFrameInterval()
        renderMutex.lock()
        let elapsed = previewRenderedAt.map { now.timeIntervalSince($0) }
        // A clock set backwards must not freeze the preview until it catches up.
        let due = elapsed.map { $0 < 0 || $0 >= interval - 0.005 } ?? true
        if due { previewRenderedAt = now }
        renderMutex.unlock()
        guard due, let image = render(at: now) else { return nil }
        renderMutex.lock()
        previewSerial = frameSerial
        renderMutex.unlock()
        return image
    }

    /// Compose the live dashboard (or the showcase, in demo mode) as of `now`.
    /// Caller must hold `renderMutex`.
    private func composeCurrent(at now: Date) -> DirtyRegion? {
        lock.lock()
        let renderLanguage = language
        let renderScriptFontMode = customScriptFontMode
        let mode = performanceMode
        let options = displayOptions
        let generation = _generation
        lock.unlock()

        // The settings window's "test flash" swaps in attention states without
        // any new metrics arriving, so it has to invalidate the content itself.
        let flashing = testFlashUntil.map { now < $0 } ?? false

        var data: DashboardData
        var key: ContentKey?
        if demoMode {
            // The showcase data waves with the clock, so there is nothing to
            // cache: every frame is new content.
            data = demoData(language: renderLanguage, now: now)
            key = nil
        } else {
            // Read cached metrics (never blocks — uses latest available values)
            lock.lock()
            guard let c = _cpu, let m = _mem, let tp = _temp, let a = _agents else {
                lock.unlock(); return nil
            }
            let visibleAgents = redactAgentDetails
                ? documentationAgents(language: renderLanguage)
                : a
            data = DashboardData(
                cpu: c, mem: m, gpu: _gpu, network: _network, fans: _fans,
                temp: tp, sys: _sys, agents: visibleAgents,
                script: redactAgentDetails
                    ? documentationScript() : scriptRunner.currentSnapshot(),
                rxHistory: _networkRxHistory, txHistory: _networkTxHistory,
                networkSampleInterval: performanceMode.fastMetricsInterval)
            lock.unlock()
            key = ContentKey(
                generation: generation,
                minute: Int((now.timeIntervalSince1970 / 60).rounded(.down)),
                script: data.script,
                language: renderLanguage,
                fontMode: renderScriptFontMode,
                redacted: redactAgentDetails,
                flashing: flashing,
                options: options)
        }

        if flashing {
            data = DashboardData(
                cpu: data.cpu, mem: data.mem, gpu: data.gpu,
                network: data.network, fans: data.fans, temp: data.temp,
                sys: data.sys,
                agents: AgentsSnapshot(
                    claude: withAttention(data.agents.claude),
                    codex: withAttention(data.agents.codex)),
                script: data.script,
                rxHistory: data.rxHistory, txHistory: data.txHistory,
                networkSampleInterval: data.networkSampleInterval)
        }

        let cadence = FrameCadence.of(agents: data.agents, fans: data.fans)
        return compose(
            data: data, key: key, language: renderLanguage,
            customScriptFontMode: renderScriptFontMode, options: options,
            now: now,
            frameInterval: Self.frameInterval(
                mode: mode, cadence: demoMode ? .active : cadence,
                options: options))
    }

}
