import CoreGraphics
import CThermalSensor
import Foundation
import ImageIO
import Testing
@testable import MacTR

/// RGBA bytes of an image, top row first.
private func pixels(of image: CGImage) throws -> [UInt8] {
    let width = image.width
    let height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(CGContext(
            data: buffer.baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return bytes
}

/// Runs `body` with no other rendering test drawing at the same time.
///
/// Core Graphics now and then paints a translucent fill or stroke in the wrong
/// colour when two threads draw into *separate* contexts at once — a few times
/// per ten thousand renders, with or without this project's code. Swift
/// Testing runs tests in parallel, which is exactly that load, and these
/// tests compare rasters byte for byte.
func withExclusiveRendering<T>(_ body: () throws -> T) rethrows -> T {
    exclusiveRenderingLock.lock()
    defer { exclusiveRenderingLock.unlock() }
    return try body()
}

private let exclusiveRenderingLock = NSLock()

/// Where and by how much two rasters differ, without printing 3.6 MB of
/// bytes into the test log when they do.
private struct RasterDifference: CustomStringConvertible {
    var worst = 0
    var count = 0
    var bounds = CGRect.null

    init(_ a: [UInt8], _ b: [UInt8], width: Int = Layout.width) {
        guard a.count == b.count else { worst = 255; count = max(a.count, b.count); return }
        for index in a.indices where a[index] != b[index] {
            worst = max(worst, abs(Int(a[index]) - Int(b[index])))
            count += 1
            let pixel = index / 4
            bounds = bounds.union(CGRect(x: pixel % width, y: pixel / width, width: 1, height: 1))
        }
    }

    var description: String {
        count == 0 ? "identical"
            : "\(count) channel values differ, by up to \(worst), within \(bounds)"
    }
}

@Suite("Layered rendering")
struct LayeredRenderingTests {

    /// A fixed instant a little way into a minute, so stepping it by a frame
    /// or a second stays inside that minute.
    private let instant = Date(timeIntervalSince1970: 1_800_000_000.10)

    /// The whole point of the layer cache is that it changes nothing on
    /// screen. Compositing is associative, so the two paths may differ only by
    /// 8-bit rounding where translucent edges stack.
    ///
    /// Every scene, because each draws things the others do not: the clock
    /// layout moves four cards, the alarm scene adds the red edges and
    /// plates. And with the seconds and the process count on, which move
    /// the clock card's rows.
    @Test("Cached layers composite to the same frame as one flat pass",
          arguments: [
            (AppLanguage.simplifiedChinese, DemoScene.busy, false),
            (AppLanguage.english, DemoScene.busy, true),
            (AppLanguage.simplifiedChinese, DemoScene.idle, true),
            (AppLanguage.english, DemoScene.idle, false),
            (AppLanguage.simplifiedChinese, DemoScene.alarm, false),
          ])
    func layeredMatchesFlat(
        language: AppLanguage, scene: DemoScene, extras: Bool
    ) throws {
        let renderer = MonitorRenderer()
        let data = renderer.demoData(
            coreCount: 14, language: language, now: instant, scene: scene)
        let options = DisplayOptions(showSeconds: extras, showProcessCount: extras)

        let (flat, layered) = try withExclusiveRendering {
            (try pixels(of: try #require(renderer.renderFlat(
                data: data, language: language, options: options, now: instant))),
             try pixels(of: try #require(renderer.renderLayered(
                data: data, language: language, options: options, now: instant))))
        }

        // A real divergence — a glyph or a bar in a different place — is a
        // difference of tens or hundreds. Rounding is one or two.
        let difference = RasterDifference(flat, layered)
        #expect(difference.worst <= 2, "\(difference)")
    }

    @Test("Frames inside one minute reuse the content layer")
    func contentIsCachedBetweenTicks() throws {
        try withExclusiveRendering {
            let renderer = MonitorRenderer()
            renderer.ingest(renderer.demoData(language: .english, now: instant))

            // Three frames at the film cadence: only motion changed.
            for frame in 0..<3 {
                let now = instant.addingTimeInterval(
                    Double(frame) * MotionTiming.cinemaInterval)
                _ = try #require(renderer.render(at: now))
            }
            #expect(renderer.contentRenderCount == 1)

            // A second later nothing drawn has changed: the clock shows
            // minutes, and so does everything that counts time.
            _ = try #require(renderer.render(at: instant.addingTimeInterval(1)))
            _ = try #require(renderer.render(at: instant.addingTimeInterval(59)))
            #expect(renderer.contentRenderCount == 1)

            // The minute turned over: the clock, countdowns and "N 分钟前".
            _ = try #require(renderer.render(at: instant.addingTimeInterval(60)))
            #expect(renderer.contentRenderCount == 2)

            // A new metrics snapshot landed within the same minute.
            renderer.ingest(renderer.demoData(language: .english, now: instant))
            _ = try #require(renderer.render(at: instant.addingTimeInterval(60.04)))
            #expect(renderer.contentRenderCount == 3)

            // A setting that changes what is drawn invalidates it too.
            renderer.configure(
                performanceMode: .balanced, customScript: .disabled,
                language: .simplifiedChinese)
            _ = try #require(renderer.render(at: instant.addingTimeInterval(60.08)))
            #expect(renderer.contentRenderCount == 4)
        }
    }

    @Test("Motion still advances while the content layer is reused")
    func motionMovesBetweenCachedFrames() throws {
        try withExclusiveRendering {
            let renderer = MonitorRenderer()
            renderer.ingest(renderer.demoData(language: .english, now: instant))

            let first = try pixels(of: try #require(renderer.render(at: instant)))
            let second = try pixels(of: try #require(
                renderer.render(at: instant.addingTimeInterval(0.25))))

            #expect(renderer.contentRenderCount == 1)
            #expect(RasterDifference(first, second).count > 0,
                    "the fan rotor and the working card's edge should have moved")
        }
    }
}

@Suite("Incremental frames")
struct IncrementalFrameTests {

    private let instant = Date(timeIntervalSince1970: 1_800_000_000.05)

    /// Showcase data with the agents put into a chosen state.
    private func data(
        _ renderer: MonitorRenderer, working: Bool, fanRPM: Double,
        attention: Bool = false, waiting: Bool = false,
        quietFor: Int? = nil
    ) -> MonitorRenderer.DashboardData {
        let demo = renderer.demoData(language: .english, now: instant)
        func agent(_ usage: AgentUsage) -> AgentUsage {
            AgentUsage(
                available: usage.available,
                todayInputTokens: usage.todayInputTokens,
                todayOutputTokens: usage.todayOutputTokens,
                secondsSinceActive: quietFor ?? usage.secondsSinceActive,
                project: usage.project, activity: usage.activity,
                quotaWindows: usage.quotaWindows,
                needsAttention: attention, isWorking: working,
                isWaiting: waiting,
                stepCurrent: usage.stepCurrent, stepTotal: usage.stepTotal,
                stepText: usage.stepText)
        }
        return MonitorRenderer.DashboardData(
            cpu: demo.cpu,
            mem: demo.mem, gpu: demo.gpu, network: demo.network,
            fans: FanSnapshot(available: true, fans: [
                FanReading(name: "System", currentRPM: fanRPM, minRPM: 0, maxRPM: 5_800),
            ]),
            temp: demo.temp, sys: demo.sys,
            agents: AgentsSnapshot(
                claude: agent(demo.agents.claude), codex: agent(demo.agents.codex)),
            script: demo.script,
            rxHistory: demo.rxHistory, txHistory: demo.txHistory,
            networkSampleInterval: demo.networkSampleInterval)
    }

    /// Patching only the dirty rectangles is an optimisation, so after any
    /// number of patched frames the picture must be the one a full repaint
    /// would have produced. A motion element drawn outside the rectangle
    /// claimed for it would be clipped here and not there, and fail this.
    ///
    /// The cases are each element at its largest: the rotor alone; a card's
    /// edge breathing — which patches only four strips along its sides, so a
    /// stroke that strayed out of them at a corner would show here — a card
    /// blinking under its 3 pt edge; one waiting; the seconds turning over
    /// beside the clock, on the grid's card and on the large one the clock
    /// has while both agents are idle.
    @Test("Twenty patched frames equal one full repaint",
          arguments: [
            (working: false, attention: false, waiting: false, seconds: false, dormant: false),
            (working: true, attention: false, waiting: false, seconds: false, dormant: false),
            (working: false, attention: true, waiting: false, seconds: false, dormant: false),
            (working: false, attention: false, waiting: true, seconds: false, dormant: false),
            (working: true, attention: false, waiting: false, seconds: true, dormant: false),
            (working: false, attention: false, waiting: false, seconds: true, dormant: true),
            (working: false, attention: false, waiting: false, seconds: false, dormant: true),
          ])
    func patchedFramesMatchFullRepaint(
        working: Bool, attention: Bool, waiting: Bool, seconds: Bool, dormant: Bool
    ) throws {
        let options = DisplayOptions(showSeconds: seconds, showProcessCount: seconds)
        func makeRenderer() -> MonitorRenderer {
            let renderer = MonitorRenderer()
            renderer.configure(
                performanceMode: .balanced, customScript: .disabled,
                language: .english, displayOptions: options)
            return renderer
        }
        let renderer = makeRenderer()
        let state = data(
            renderer, working: working, fanRPM: 2_400,
            attention: attention, waiting: waiting,
            quietFor: dormant ? 2 * 3600 : nil)
        renderer.ingest(state)
        #expect(MonitorRenderer.layoutMode(for: state.agents, options: options)
                == (dormant ? .ambient : .work))

        let cadence = FrameCadence.of(agents: state.agents, fans: state.fans)
        #expect(cadence == (working || attention ? .active : .fan))
        let interval = MonitorRenderer.frameInterval(
            mode: .balanced, cadence: cadence, options: options)

        // A second renderer that has only ever drawn the final instant: its
        // first frame is necessarily a full repaint.
        let reference = makeRenderer()
        reference.ingest(state)

        let (patched, repainted) = try withExclusiveRendering {
            var last = instant
            var image: CGImage?
            // Twenty frames are under two seconds: inside one minute, so
            // the content layer is never redrawn.
            for frame in 0..<20 {
                last = instant.addingTimeInterval(Double(frame) * interval)
                image = renderer.render(at: last)
            }
            return (try pixels(of: try #require(image)),
                    try pixels(of: try #require(reference.render(at: last))))
        }
        #expect(renderer.contentRenderCount == 1)
        #expect(reference.contentRenderCount == 1)

        let difference = RasterDifference(patched, repainted)
        #expect(difference.count == 0, "\(difference)")
    }

    @Test("Only what moved is reported dirty")
    func dirtyRegionIsMinimal() throws {
        try withExclusiveRendering {
            let renderer = MonitorRenderer()
            let frameArea = CGFloat(Layout.width * Layout.height)
            func dirty(at offset: Double) -> DirtyRegion? {
                renderer.renderFrame(at: instant.addingTimeInterval(offset)) { $0.dirty }
            }
            func area(_ region: DirtyRegion?) -> CGFloat {
                guard case .rects(let rects)? = region else { return frameArea }
                return rects.reduce(0) { $0 + $1.width * $1.height }
            }

            // A parked fan and idle agents: nothing on the panel moves. There
            // was a mascot that never held still, so there was never a frame
            // like this one.
            renderer.ingest(data(renderer, working: false, fanRPM: 0))
            #expect(dirty(at: 0) == .everything, "the first frame has no predecessor")
            let quiet = dirty(at: 0.1)
            #expect(quiet == .rects([]))

            // A turning fan adds the rotor — still a sliver of the frame.
            renderer.ingest(data(renderer, working: false, fanRPM: 2_400))
            #expect(dirty(at: 0.2) == .everything, "new data repaints everything")
            let fan = dirty(at: 0.3)
            #expect(area(fan) > area(quiet))
            #expect(area(fan) < frameArea * 0.03)

            // Working agents breathe at the edge of their cards: the edges
            // repaint, the text inside them stays put. It was the whole of
            // both columns — over half the frame, 24 times a second.
            renderer.ingest(data(renderer, working: true, fanRPM: 2_400))
            _ = dirty(at: 0.4)
            let working = dirty(at: 0.5)
            #expect(area(working) > area(fan))
            #expect(area(working) < frameArea * 0.1)

            // A card that blinks changes under its text, and is repainted
            // whole. 1.0 and 1.6 fall either side of a half-second.
            renderer.ingest(data(renderer, working: false, fanRPM: 2_400, attention: true))
            _ = dirty(at: 1.0)
            let blinking = dirty(at: 1.6)
            #expect(area(blinking) > frameArea * 0.45)
            #expect(area(blinking) < frameArea * 0.65)

            // One that has settled into waiting does not move at all.
            renderer.ingest(data(renderer, working: false, fanRPM: 0, waiting: true))
            _ = dirty(at: 2.0)
            #expect(dirty(at: 2.1) == .rects([]))

            // With seconds on the clock, a frame in the same second is still
            // nothing, and the next second is the two digits and no more.
            let options = DisplayOptions(showSeconds: true)
            renderer.configure(
                performanceMode: .balanced, customScript: .disabled,
                language: .english, displayOptions: options)
            #expect(dirty(at: 3.0) == .everything, "a setting repaints everything")
            #expect(dirty(at: 3.3) == .rects([]))
            let tick = dirty(at: 4.0)
            #expect(tick == .rects([
                renderer.clockLayout(.work, options: options).secondsBounds.integral,
            ]))
            #expect(area(tick) < frameArea * 0.002)
        }
    }

    /// A frame in which nothing moved must leave the picture alone and still
    /// be a frame the encoder can follow: the one after it patches as usual.
    @Test("An empty frame keeps the picture and the encoder's place")
    func emptyFrameIsHarmless() throws {
        try withExclusiveRendering {
            let renderer = MonitorRenderer()
            renderer.ingest(data(renderer, working: false, fanRPM: 0))
            let encoder = PanelFrameEncoder()
            func absorb(at offset: Double) -> DirtyRegion? {
                renderer.renderFrame(at: instant.addingTimeInterval(offset)) {
                    encoder.absorb($0, brightness: 6, rotate180: true)
                    return $0.dirty
                }
            }
            #expect(absorb(at: 0) == .everything)
            let before = encoder.processedBytes
            let image = try pixels(of: try #require(renderer.latestImage()))
            #expect(absorb(at: 0.5) == .rects([]))
            #expect(absorb(at: 1.0) == .rects([]))
            #expect(encoder.processedBytes == before)
            #expect(try pixels(of: try #require(renderer.latestImage())) == image)
        }
    }

    /// A working card's edge breathes over five seconds, in steps. Repainting
    /// it on every one of 120 frames would mostly redraw the same pixels.
    @Test("A breathing edge is repainted only when its colour can change")
    func breathingIsQuantised() {
        let renderer = MonitorRenderer()
        let usage = data(renderer, working: true, fanRPM: 0).agents.claude
        let styles = (0..<120).map { frame in
            renderer.agentTintStyle(
                usage: usage, t: Double(frame) * MotionTiming.cinemaInterval)
        }
        let changes = zip(styles, styles.dropFirst()).filter { $0 != $1 }.count
        #expect(changes <= 66, "two sides of 32 steps, give or take the ends")
        #expect(changes >= 60, "and none of them skipped")

        // Only the edge swings. The wash under the text holds still, so the
        // text's contrast does.
        let edge = styles.map(\.strokeAlpha)
        #expect(abs((edge.min() ?? 0) - 0.3) < 0.001)
        #expect(abs((edge.max() ?? 0) - 0.9) < 0.02)
        #expect(Set(styles.map(\.fillAlpha)).count == 1)
        #expect(zip(styles, styles.dropFirst()).allSatisfy {
            $0.differsOnlyInEdge(from: $1)
        })
    }

    /// What the card says about its agent, in the order it matters.
    @Test("Waiting outranks working, and an idle card is plain")
    func tintFollowsState() {
        let renderer = MonitorRenderer()
        func style(
            working: Bool = false, attention: Bool = false, waiting: Bool = false,
            t: Double = 0
        ) -> MonitorRenderer.TintStyle {
            renderer.agentTintStyle(
                usage: data(
                    renderer, working: working, fanRPM: 0,
                    attention: attention, waiting: waiting).agents.claude,
                t: t)
        }

        #expect(style() == MonitorRenderer.TintStyle(), "idle draws nothing")
        #expect(style(working: true).tone == .working)
        #expect(style(working: true, waiting: true).tone == .waiting)

        // Waiting holds still; only the first ten seconds of it blink.
        #expect(style(waiting: true, t: 0) == style(waiting: true, t: 0.5))
        let on = style(attention: true, t: 0)
        let off = style(attention: true, t: 0.5)
        #expect(on.tone == .waiting && off.tone == .waiting)
        #expect(on.fillAlpha > off.fillAlpha)
        #expect(!on.differsOnlyInEdge(from: off))

        // The flash is the start of waiting, never a state apart from it.
        #expect(data(renderer, working: false, fanRPM: 0, attention: true)
            .agents.claude.isWaiting)
    }

    @Test("A raster patched frame by frame equals one processed whole",
          arguments: [(6, true), (1, true), (4, false)])
    func encoderPatchesMatchWholeFrame(brightness: Int, rotate180: Bool) throws {
        let renderer = MonitorRenderer()
        renderer.ingest(data(renderer, working: true, fanRPM: 2_400))

        let incremental = PanelFrameEncoder()
        var expected = try withExclusiveRendering {
            for frame in 0..<12 {
                let now = instant.addingTimeInterval(
                    Double(frame) * MotionTiming.cinemaInterval)
                let absorbed = renderer.renderFrame(at: now) {
                    incremental.absorb($0, brightness: brightness, rotate180: rotate180)
                }
                #expect(absorbed == true)
            }
            // The same final frame through the one-shot passes the CLI modes use.
            return try pixels(of: try #require(renderer.latestImage()))
        }
        expected.withUnsafeMutableBufferPointer { buffer in
            if rotate180 {
                mactrRotate180(buffer.baseAddress, Layout.width * Layout.height)
            }
            mactrMultiplyRGB(
                buffer.baseAddress, Layout.width * Layout.height,
                Double(Brightness.factor(for: brightness)))
        }
        let difference = RasterDifference(incremental.processedBytes, expected)
        #expect(difference.count == 0, "\(difference)")
        #expect(incremental.jpeg() != nil)
    }

    /// The encoder keeps its raster only while it sees every frame. Something
    /// else rendering in between — the preview window — must not leave it
    /// holding stale pixels.
    @Test("A missed frame or a changed setting reprocesses everything")
    func encoderRecoversFromGaps() throws {
        func solid(_ value: UInt8) throws -> CGContext {
            let context = try #require(CGContext(
                data: nil, width: 8, height: 4, bitsPerComponent: 8,
                bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            for index in 0..<(8 * 4 * 4) { bytes[index] = value }
            return context
        }
        let sliver = DirtyRegion.rects([CGRect(x: 0, y: 0, width: 1, height: 1)])
        let encoder = PanelFrameEncoder(width: 8, height: 4)

        encoder.absorb(
            RenderedFrame(context: try solid(10), dirty: .everything, serial: 1),
            brightness: 1, rotate180: false)
        // Consecutive: only the claimed pixel is taken.
        encoder.absorb(
            RenderedFrame(context: try solid(20), dirty: sliver, serial: 2),
            brightness: 1, rotate180: false)
        #expect(encoder.processedBytes.filter { $0 == 20 }.count == 4)

        // Serial 3 was never seen, so serial 4's sliver cannot be trusted.
        encoder.absorb(
            RenderedFrame(context: try solid(30), dirty: sliver, serial: 4),
            brightness: 1, rotate180: false)
        #expect(encoder.processedBytes.allSatisfy { $0 == 30 })

        // Turning the panel over invalidates every pixel already placed.
        encoder.absorb(
            RenderedFrame(context: try solid(40), dirty: sliver, serial: 5),
            brightness: 1, rotate180: true)
        #expect(encoder.processedBytes.allSatisfy { $0 == 40 })
    }

    @Test("A rectangle lands where rotating the whole raster would put it")
    func processRectRotates() {
        let width = 4, height = 3
        let source = (0..<(width * height)).flatMap { index -> [UInt8] in
            [UInt8(index), UInt8(index), UInt8(index), 255]
        }
        var destination = [UInt8](repeating: 200, count: source.count)
        // The 2×1 strip at column 1, row 0: pixels 1 and 2.
        mactrProcessRect(source, &destination, width, height, 1, 0, 2, 1, 1, 1.0)

        // Rotated 180°, pixel i moves to (count - 1 - i): 1 → 10, 2 → 9.
        for index in 0..<(width * height) {
            let expected: UInt8 = switch index {
            case 10: 1
            case 9: 2
            default: 200
            }
            #expect(destination[index * 4] == expected, "pixel \(index)")
        }
    }
}

@Suite("Frame cadence")
struct FrameCadenceTests {

    private func agents(working: Bool = false, attention: Bool = false) -> AgentsSnapshot {
        let quiet = AgentUsage(
            available: true, todayInputTokens: 0, todayOutputTokens: 0,
            secondsSinceActive: nil, project: nil, activity: nil,
            quotaWindows: [])
        let busy = AgentUsage(
            available: true, todayInputTokens: 0, todayOutputTokens: 0,
            secondsSinceActive: 1, project: nil, activity: nil,
            quotaWindows: [], needsAttention: attention, isWorking: working)
        return AgentsSnapshot(claude: busy, codex: quiet)
    }

    private func fans(rpm: Double?) -> FanSnapshot {
        FanSnapshot(
            available: true,
            fans: rpm.map {
                [FanReading(name: "System", currentRPM: $0, minRPM: 0, maxRPM: 6_000)]
            } ?? [])
    }

    @Test("Nothing moving is idle")
    func idle() {
        #expect(FrameCadence.of(agents: agents(), fans: fans(rpm: nil)) == .idle)
        #expect(FrameCadence.of(agents: nil, fans: nil) == .idle)
    }

    @Test("A turning fan alone asks for the fan cadence")
    func fanOnly() {
        #expect(FrameCadence.of(agents: agents(), fans: fans(rpm: 1_800)) == .fan)
    }

    /// A MacBook Pro parks its fans at 0 RPM. That used to hold the panel at
    /// the fan frame rate all day to animate a rotor that was not turning.
    @Test("A parked fan is idle, not animation")
    func parkedFanIsIdle() {
        #expect(FrameCadence.of(agents: agents(), fans: fans(rpm: 0)) == .idle)
    }

    /// Nothing else is: a busy CPU used to be, for a mascot's lightning.
    @Test("A working agent, or one that has just finished, is active")
    func active() {
        #expect(FrameCadence.of(
            agents: agents(working: true), fans: fans(rpm: nil)) == .active)
        #expect(FrameCadence.of(
            agents: agents(attention: true), fans: fans(rpm: 1_800)) == .active)
    }

    /// The clock's seconds need a frame a second and no more than that: the
    /// idle panel in Eco goes from one frame every two seconds to one a
    /// second, and every faster cadence is left alone.
    @Test("Seconds on the clock cap the frame interval at one second",
          arguments: PerformanceMode.allCases)
    func secondsCapTheInterval(mode: PerformanceMode) {
        let shown = DisplayOptions(showSeconds: true)
        for cadence in [FrameCadence.idle, .fan, .active] {
            let plain = MonitorRenderer.frameInterval(
                mode: mode, cadence: cadence, options: DisplayOptions())
            let capped = MonitorRenderer.frameInterval(
                mode: mode, cadence: cadence, options: shown)
            #expect(plain == mode.frameInterval(for: cadence))
            #expect(capped == min(plain, 1))
            // Slow enough to be sent on the second rather than by a timer.
            if capped == 1 { #expect(capped >= FramePacer.alignThreshold) }
        }
    }

    /// A frame rate that does not divide the panel's refresh is shown with
    /// uneven holds — 30 fps on 48 Hz alternates one and two refreshes.
    @Test("Every animation rate divides the 48 Hz panel refresh evenly",
          arguments: PerformanceMode.allCases)
    func ratesDivideRefresh(mode: PerformanceMode) {
        for rate in [mode.activeFramesPerSecond, mode.fanFramesPerSecond] {
            let holds = MotionTiming.panelRefreshHz / rate
            #expect(holds == holds.rounded(), "\(rate) fps holds \(holds) refreshes")
            #expect(rate <= MotionTiming.panelRefreshHz)
        }
    }

    @Test("Smooth animates at the film cadence, the fan included")
    func smoothIsCinema() {
        #expect(PerformanceMode.smooth.activeFramesPerSecond == 24)
        for cadence in [FrameCadence.active, .fan] {
            #expect(PerformanceMode.smooth.frameInterval(for: cadence)
                    == MotionTiming.cinemaInterval)
        }
        #expect(PerformanceMode.smooth.frameInterval(for: .idle) == 0.5)
    }

    /// Eco is what the app is left running in. Its two frames a second, one
    /// with only the fan turning, are slow enough to follow the wall clock
    /// like idle frames do rather than a frame timer.
    @Test("Eco animates at 2 fps and Balanced at 12")
    func slowerModes() {
        #expect(PerformanceMode.eco.activeFramesPerSecond == 2)
        #expect(PerformanceMode.eco.fanFramesPerSecond == 1)
        #expect(PerformanceMode.eco.frameInterval(for: .idle) == 2)
        for cadence in [FrameCadence.active, .fan, .idle] {
            let interval = PerformanceMode.eco.frameInterval(for: cadence)
            #expect(interval >= FramePacer.alignThreshold)
            #expect(!MotionTiming.isPanelPaced(interval))
        }

        #expect(PerformanceMode.balanced.activeFramesPerSecond == 12)
        #expect(PerformanceMode.balanced.fanFramesPerSecond == 6)
        #expect(PerformanceMode.balanced.frameInterval(for: .idle) == 1)
    }

    @Test("A mode never animates faster than the one above it")
    func modesAreOrdered() {
        let modes: [PerformanceMode] = [.eco, .balanced, .smooth]
        for (slower, faster) in zip(modes, modes.dropFirst()) {
            #expect(slower.activeFramesPerSecond < faster.activeFramesPerSecond)
            #expect(slower.fanFramesPerSecond < faster.fanFramesPerSecond)
            #expect(slower.idleFrameInterval > faster.idleFrameInterval)
            #expect(slower.fanFramesPerSecond <= slower.activeFramesPerSecond)
        }
    }

    /// Four identical blades repeat every quarter turn; a step past half of
    /// that reads as spinning backwards.
    @Test("The rotor never steps far enough to alias, at any cadence",
          arguments: PerformanceMode.allCases)
    func rotorStepStaysUnambiguous(mode: PerformanceMode) {
        for cadence in [FrameCadence.fan, .active] {
            let interval = mode.frameInterval(for: cadence)
            let fastest = MotionTiming.maxRotorStepTurns / interval
            #expect(fastest * interval < 1.0 / 8)
        }
    }
}

@Suite("Frame pacing")
struct FramePacerTests {

    @Test("Animation frames are spaced from when each was due, not when it finished")
    func animationIsDriftFree() {
        var pacer = FramePacer()
        let interval = MotionTiming.cinemaInterval
        var start = 100.0
        var wakeTimes: [Double] = []
        // Work time varies frame to frame; the cadence must not.
        for work in [0.004, 0.012, 0.006, 0.020, 0.003] {
            let delay = pacer.delay(
                interval: interval, frameStart: start,
                frameStartWall: 5_000 + start, now: start + work)
            start = start + work + delay
            wakeTimes.append(start)
        }
        for (index, wake) in wakeTimes.enumerated() {
            let expected = 100.0 + Double(index + 1) * interval
            #expect(abs(wake - expected) < 1e-9)
        }
    }

    @Test("An overrun frame is followed immediately, with no catch-up burst")
    func overrunDoesNotCascade() {
        var pacer = FramePacer()
        let interval = MotionTiming.cinemaInterval
        // This frame took three intervals.
        #expect(pacer.delay(
            interval: interval, frameStart: 10, frameStartWall: 10,
            now: 10 + interval * 3) == 0)
        // The next one is paced from where the late one ended, not from the
        // schedule it missed.
        let resumed = 10 + interval * 3
        let delay = pacer.delay(
            interval: interval, frameStart: resumed, frameStartWall: resumed,
            now: resumed + 0.005)
        #expect(abs(delay - (interval - 0.005)) < 1e-9)
    }

    @Test("Idle frames land just after each clock tick")
    func idleAlignsToSeconds() {
        var pacer = FramePacer()
        // Drawn at xx.37, sent 30 ms later: sleep to the next whole second,
        // plus the safety offset.
        let delay = pacer.delay(
            interval: 1, frameStart: 50, frameStartWall: 1_000.37, now: 50.03)
        #expect(abs(delay - (0.63 + FramePacer.tickOffset - 0.03)) < 1e-9)

        // Woken on schedule, the following frame is exactly one second on.
        let next = pacer.delay(
            interval: 1, frameStart: 50.03 + delay,
            frameStartWall: 1_001 + FramePacer.tickOffset,
            now: 50.03 + delay + 0.03)
        #expect(abs(next - 0.97) < 1e-9)
    }

    @Test("Eco's two-second idle lands on even seconds")
    func ecoAlignsToEvenSeconds() {
        var pacer = FramePacer()
        let delay = pacer.delay(
            interval: 2, frameStart: 0, frameStartWall: 1_001.5, now: 0)
        #expect(abs(delay - (0.5 + FramePacer.tickOffset)) < 1e-9)
    }
}

@Suite("Frame encoding")
struct FrameEncodingTests {

    @Test("Rotating in place reverses the pixels and keeps each one intact")
    func rotate180ReversesPixels() {
        // 3×1, 2×2 and an odd count with a middle pixel that must not move.
        for count in [3, 4, 5] {
            var raster = (0..<count).flatMap { index -> [UInt8] in
                let value = UInt8(index * 10)
                return [value, value + 1, value + 2, value + 3]
            }
            let original = raster
            raster.withUnsafeMutableBufferPointer {
                mactrRotate180($0.baseAddress, count)
            }
            for index in 0..<count {
                let mirrored = count - 1 - index
                #expect(Array(raster[index * 4..<index * 4 + 4])
                        == Array(original[mirrored * 4..<mirrored * 4 + 4]))
            }
        }
    }

    /// Reusing the previous pixel's answer is only sound if it is the answer.
    @Test("The flat-run shortcut gives the same bytes as pixel-by-pixel gain")
    func brightnessRunsMatchSinglePixels() {
        let colours: [[UInt8]] = [
            [20, 23, 34, 255], [20, 23, 34, 255], [20, 23, 34, 255],
            [244, 150, 174, 255], [244, 150, 174, 255],
            [0, 0, 0, 255], [0, 0, 0, 255],
            [239, 68, 68, 255], [20, 23, 34, 255], [20, 23, 34, 255],
        ]
        let factor = Double(Brightness.factor(for: 6))

        var run = colours.flatMap { $0 }
        run.withUnsafeMutableBufferPointer {
            mactrMultiplyRGB($0.baseAddress, colours.count, factor)
        }

        let single = colours.flatMap { colour -> [UInt8] in
            var pixel = colour
            pixel.withUnsafeMutableBufferPointer {
                mactrMultiplyRGB($0.baseAddress, 1, factor)
            }
            return pixel
        }
        #expect(run == single)
    }

    /// The encoder used to draw through a 180° transform; it now copies
    /// upright and reverses the buffer. Same picture, checked end to end.
    @Test("The encoded frame comes out upside down when asked")
    func encodeRotates() throws {
        try withExclusiveRendering {
            let width = 64
            let height = 32
            let context = try #require(CGContext(
                data: nil, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // White block in the image's top-left quarter (CG's origin is bottom-left).
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: height / 2, width: width / 2, height: height / 2))
            let source = try #require(context.makeImage())

            func brightQuadrants(rotate180: Bool) throws -> [Bool] {
                let jpeg = try #require(JPEGEncoder.encode(
                    source, brightness: 1, rotate180: rotate180))
                let decodeSource = try #require(
                    CGImageSourceCreateWithData(jpeg as CFData, nil))
                let decoded = try #require(
                    CGImageSourceCreateImageAtIndex(decodeSource, 0, nil))
                let bytes = try pixels(of: decoded)
                // Centres of: top-left, top-right, bottom-left, bottom-right.
                return [(width / 4, height / 4), (3 * width / 4, height / 4),
                        (width / 4, 3 * height / 4), (3 * width / 4, 3 * height / 4)]
                    .map { x, y in bytes[(y * width + x) * 4] > 128 }
            }

            #expect(try brightQuadrants(rotate180: false) == [true, false, false, false])
            #expect(try brightQuadrants(rotate180: true) == [false, false, false, true])
        }
    }

    @Test("The quality search resumes just above the last fit, under the cap")
    func qualitySearchStart() {
        // Drifts back up a step at a time after a heavy frame…
        #expect(abs(JPEGEncoder.startingQuality(lastGood: 0.7, cap: 0.9) - 0.75) < 1e-9)
        // …but never past the cap, whether that is still or motion quality.
        #expect(JPEGEncoder.startingQuality(lastGood: 0.9, cap: 0.9) == 0.9)
        #expect(JPEGEncoder.startingQuality(lastGood: 0.9, cap: 0.8) == 0.8)
    }
}
