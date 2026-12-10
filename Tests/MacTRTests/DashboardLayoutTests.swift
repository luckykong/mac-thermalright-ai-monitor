import AppKit
import Foundation
import Testing
@testable import MacTR

@Suite("Dashboard layouts: work and clock")
struct DashboardLayoutTests {
    private let renderer = MonitorRenderer()

    private func usage(
        quietFor seconds: Int?, working: Bool = false, waiting: Bool = false,
        available: Bool = true, others: Int = 0, othersWaiting: Int = 0,
        quotaUsed: [Double] = []
    ) -> AgentUsage {
        AgentUsage(
            available: available, todayInputTokens: 0, todayOutputTokens: 0,
            secondsSinceActive: seconds, project: nil, activity: nil,
            quotaWindows: quotaUsed.map {
                QuotaWindow(
                    label: "5h", usedPercent: $0,
                    resetsAt: Date().addingTimeInterval(3600))
            },
            isWorking: working, isWaiting: waiting,
            otherSessions: others, otherSessionsWaiting: othersWaiting)
    }

    // MARK: When

    @Test("An agent is dormant after half an hour of nothing, and never while it has something going on")
    func dormancy() {
        #expect(!usage(quietFor: 29 * 60).isDormant)
        #expect(usage(quietFor: 30 * 60).isDormant)
        #expect(usage(quietFor: nil).isDormant, "no session at all")
        #expect(usage(quietFor: nil, available: false).isDormant, "not installed")
        // A build that has run for forty minutes would not be "working" any
        // more, but one at twenty-nine is, however long ago it last wrote.
        #expect(!usage(quietFor: 40 * 60, working: true).isDormant)
        #expect(!usage(quietFor: 40 * 60, waiting: true).isDormant)
    }

    @Test("The clock layout needs both agents dormant, and the setting on")
    func layoutFollowsAgents() {
        let dormant = usage(quietFor: 3 * 3600)
        let recent = usage(quietFor: 10 * 60)
        let working = usage(quietFor: 3, working: true)
        func mode(_ claude: AgentUsage, _ codex: AgentUsage, ambient: Bool = true) -> LayoutMode {
            MonitorRenderer.layoutMode(
                for: AgentsSnapshot(claude: claude, codex: codex),
                options: DisplayOptions(ambientWhenIdle: ambient))
        }
        #expect(mode(dormant, dormant) == .ambient)
        #expect(mode(dormant, recent) == .work)
        #expect(mode(working, dormant) == .work)
        #expect(mode(dormant, dormant, ambient: false) == .work)
        #expect(DisplayOptions().ambientWhenIdle, "on unless turned off")
        #expect(!DisplayOptions().showSeconds && !DisplayOptions().showProcessCount)
    }

    // MARK: Where

    /// The eight card outlines are the same in both layouts — the backdrop
    /// is drawn once — and two pairs of cards trade places in them.
    @Test("The clock and custom card trade places with the two agents")
    func cardsTradePlaces() {
        typealias R = MonitorRenderer
        #expect(R.clockCard(.work).rect == R.bottomCard(2).rect)
        #expect(R.scriptCard(.work).rect == R.bottomCard(1).rect)
        #expect(R.agentCard(0, .work).rect == Layout.agentCardRect(0))
        #expect(R.agentCard(1, .work).rect == Layout.agentCardRect(1))

        #expect(R.clockCard(.ambient).rect == Layout.agentCardRect(0))
        #expect(R.scriptCard(.ambient).rect == Layout.agentCardRect(1))
        #expect(R.agentCard(0, .ambient).rect == R.bottomCard(1).rect)
        #expect(R.agentCard(1, .ambient).rect == R.bottomCard(2).rect)

        for layout in [LayoutMode.work, .ambient] {
            let moved = [
                R.clockCard(layout), R.scriptCard(layout),
                R.agentCard(0, layout), R.agentCard(1, layout),
            ].map(\.rect)
            let places = [
                R.bottomCard(1).rect, R.bottomCard(2).rect,
                Layout.agentCardRect(0), Layout.agentCardRect(1),
            ]
            #expect(moved.allSatisfy(places.contains))
            #expect(Set(moved.map { "\($0)" }).count == 4, "no two on one card")
        }
        #expect(R.clockCard(.ambient).isLarge && !R.clockCard(.work).isLarge)
    }

    /// Everything on the clock card is placed by one function, for two card
    /// sizes and four combinations of options. None of them may put a row
    /// outside the card or over another.
    @Test("Every clock arrangement fits its card",
          arguments: [LayoutMode.work, .ambient],
          [(false, false), (true, false), (false, true), (true, true)])
    func clockFitsItsCard(layout: LayoutMode, extras: (Bool, Bool)) throws {
        let (seconds, processes) = extras
        let options = DisplayOptions(showSeconds: seconds, showProcessCount: processes)
        let clock = renderer.clockLayout(layout, options: options)
        let card = clock.card
        let inner = CGRect(
            x: card.left, y: card.y, width: card.innerWidth, height: card.h)

        // The widest time there is.
        let timeWidth = TextMetrics.width(of: "00:00", font: clock.timeFont)
        #expect(clock.showsSeconds == seconds)
        if seconds {
            let left = CGFloat(clock.timeX ?? 0)
            #expect(left >= inner.minX)
            #expect(left + timeWidth <= CGFloat(clock.secondsX))
            #expect(inner.insetBy(dx: -2, dy: 0).contains(clock.secondsBounds))
            // On the baseline of the hours and minutes.
            let timeBaseline = CGFloat(clock.timeY) + clock.timeFont.ascender
            let secondsBaseline = CGFloat(clock.secondsY) + clock.secondsFont.ascender
            #expect(abs(timeBaseline - secondsBaseline) <= 1)
        } else {
            #expect(timeWidth <= inner.width)
        }

        func height(_ font: NSFont) -> Int {
            Int((font.ascender - font.descender).rounded(.up))
        }
        // Top to bottom: time, date, fan, disk, its bar, the busiest process.
        #expect(clock.dateY + height(clock.dateFont) <= clock.fanY)
        #expect(clock.fanY + height(clock.valueFont) <= clock.diskY + 4)
        #expect(clock.diskY + height(clock.valueFont) <= clock.diskBarY + 4)
        #expect(clock.diskBarY + clock.diskBarHeight <= clock.busiestY + 4)
        #expect(clock.busiestY + height(clock.valueFont) <= card.y + card.h - 8)

        // The fan's reading and the process count share a row, whatever the
        // fan is doing: two fans at full speed give up the unit, not the row.
        let loud = FanSnapshot(available: true, fans: [
            FanReading(name: "Left", currentRPM: 5_800, minRPM: 0, maxRPM: 5_800),
            FanReading(name: "Right", currentRPM: 5_800, minRPM: 0, maxRPM: 5_800),
        ])
        for language in [AppLanguage.simplifiedChinese, .english] {
            let row = renderer.fanRow(
                fans: loud, language: language, clock: clock, options: options)
            let labelEnd = row.labelX
                + TextMetrics.width(of: row.label, font: clock.valueFont)
            let count = TextMetrics.width(
                of: MonitorRenderer.processCountText(8_888, language: language),
                font: clock.labelFont)
            #expect(labelEnd <= CGFloat(card.right) - (processes ? count + 10 : 0))
            #expect(row.label.hasPrefix("5800"))
            if !processes { #expect(row.label == "5800 RPM ×2") }
        }

        // The rotor stands inside the card, level with its reading.
        let fans = FanSnapshot(available: true, fans: [
            FanReading(name: "System", currentRPM: 2_400, minRPM: 0, maxRPM: 5_800),
        ])
        let pose = renderer.rotorPose(
            fans: fans, language: .english, clock: clock, t: 0, frameInterval: 0.5)
        let bounds = renderer.rotorBounds(try #require(pose))
        #expect(card.rect.contains(bounds))
        #expect(bounds.minY >= CGFloat(clock.dateY))
    }

    // MARK: What the agent cards say

    @Test("\"Working\" gains a duration once the transcript has been silent a while")
    func workingText() {
        func text(_ quiet: Int?, _ language: AppLanguage) -> String {
            MonitorRenderer.workingText(
                usage: usage(quietFor: quiet, working: true), language: language)
        }
        #expect(text(3, .simplifiedChinese) == "工作中")
        #expect(text(89, .simplifiedChinese) == "工作中")
        #expect(text(90, .simplifiedChinese) == "工作中 · 已 1 分钟")
        #expect(text(12 * 60 + 8, .simplifiedChinese) == "工作中 · 已 12 分钟")
        #expect(text(nil, .english) == "WORKING")
        #expect(text(200, .english) == "WORKING · 3 MIN")
    }

    @Test("Other sessions are counted, the waiting ones first")
    func otherSessions() {
        func text(_ others: Int, _ waiting: Int, _ language: AppLanguage) -> String? {
            MonitorRenderer.otherSessionsText(
                usage: usage(quietFor: 3, working: true, others: others, othersWaiting: waiting),
                language: language)
        }
        #expect(text(0, 0, .simplifiedChinese) == nil)
        #expect(text(2, 0, .simplifiedChinese) == "另有 2 个在工作")
        #expect(text(3, 1, .simplifiedChinese) == "另有 1 个在等你")
        #expect(text(1, 0, .english) == "+1 working")
        #expect(text(2, 2, .english) == "+2 waiting")
        // More waiting than there are is not a thing.
        #expect(usage(quietFor: 3, others: 1, othersWaiting: 5).otherSessionsWaiting == 1)
    }

    // MARK: The busiest process

    private func used(_ cpu: Double, joules: Double = 0, started: UInt64 = 10) -> ProcessUsage {
        ProcessUsage(startedAt: started, cpuSeconds: cpu, joules: joules)
    }

    @Test("The busiest process is the one whose CPU time grew most")
    func busiestProcess() throws {
        let top = try #require(ProcessSampler.busiest(
            previous: [1: used(100, joules: 50), 2: used(3, joules: 1), 3: used(9)],
            current: [1: used(101, joules: 52), 2: used(15, joules: 31), 3: used(9)],
            previousAt: 1_000, elapsed: 6))
        // Not the one that has used most in all: the one using most now.
        #expect(top.pid == 2)
        #expect(abs(top.cpuPercent - 200) < 0.001)
        #expect(abs(try #require(top.watts) - 5) < 0.001)
    }

    @Test("A process is measured only over time it was watched for")
    func busiestProcessEdges() throws {
        // Started since the last look: everything it has used counts.
        let fresh = try #require(ProcessSampler.busiest(
            previous: [1: used(5)],
            current: [1: used(6), 7: used(4, joules: 8, started: 1_500)],
            previousAt: 1_000, elapsed: 2))
        #expect(fresh.pid == 7)
        #expect(abs(fresh.cpuPercent - 200) < 0.001)

        // Older than the last look yet absent from it: its past is not this
        // interval's, however much of it there is.
        let appeared = try #require(ProcessSampler.busiest(
            previous: [1: used(5)],
            current: [1: used(6), 7: used(4_000, started: 500)],
            previousAt: 1_000, elapsed: 2))
        #expect(appeared.pid == 1)

        // A pid handed to a new process is a new process.
        let reused = try #require(ProcessSampler.busiest(
            previous: [1: used(900, started: 10)],
            current: [1: used(1, started: 1_200), 2: used(0)],
            previousAt: 1_000, elapsed: 2))
        #expect(reused.pid == 1)
        #expect(abs(reused.cpuPercent - 50) < 0.001)

        // No energy count (Intel): a share, and no power.
        #expect(try #require(ProcessSampler.busiest(
            previous: [1: used(5)], current: [1: used(6)],
            previousAt: 1_000, elapsed: 2)).watts == nil)
        // The same answer however the dictionary happens to be ordered.
        #expect(ProcessSampler.busiest(
            previous: [4: used(1), 9: used(1)], current: [4: used(2), 9: used(2)],
            previousAt: 1_000, elapsed: 2)?.pid == 4)
        // Nothing ran; or no time passed.
        #expect(ProcessSampler.busiest(
            previous: [1: used(5)], current: [1: used(5)],
            previousAt: 1_000, elapsed: 2) == nil)
        #expect(ProcessSampler.busiest(
            previous: [1: used(5)], current: [1: used(6)],
            previousAt: 1_000, elapsed: 0) == nil)
    }

    @Test("The sampler finds this very process when it is the one working")
    func samplerSeesItself() throws {
        let sampler = ProcessSampler()
        #expect(sampler.sample() == nil)   // Nothing to compare with yet.
        var found: TopProcess?
        // Other tests, and the rest of the machine, are running too: allow
        // a few tries for this process to come out on top of them.
        for _ in 0..<5 where found?.name != ProcessSampler.name(of: getpid()) {
            let until = Date().addingTimeInterval(0.25)
            var spin = 0.0
            while Date() < until { spin += sin(spin + 1) }
            found = sampler.sample()
        }
        let top = try #require(found)
        #expect(!top.name.isEmpty)
        #expect(top.cpuPercent > 1)
    }

    @Test("Power is written to two figures, and not at all when there is none")
    func watts() {
        #expect(MonitorRenderer.formatWatts(46.3) == "46 W")
        #expect(MonitorRenderer.formatWatts(9.96) == "10 W")
        #expect(MonitorRenderer.formatWatts(4.21) == "4.2 W")
        #expect(MonitorRenderer.formatWatts(0.148) == "0.1 W")
        #expect(MonitorRenderer.formatWatts(0.029) == "0.03 W")
        #expect(MonitorRenderer.formatWatts(0.004) == nil)
    }

    @Test("Uptime is days and hours, or hours and minutes on the first day")
    func uptime() {
        #expect(MonitorRenderer.uptimeText(seconds: 27 * 3600 + 180, language: .simplifiedChinese) == "1天 3时")
        #expect(MonitorRenderer.uptimeText(seconds: 27 * 3600 + 180, language: .english) == "1d 3h")
        #expect(MonitorRenderer.uptimeText(seconds: 5 * 3600 + 42 * 60, language: .simplifiedChinese) == "5时 42分")
        #expect(MonitorRenderer.uptimeText(seconds: 59, language: .english) == "0h 0m")
    }

    @Test("A hot chip gets a red edge only once macOS reports thermal pressure")
    func thermalEdges() {
        func edges(cpu: Double?, gpu: Double?, state: ProcessInfo.ThermalState) -> [Bool] {
            let edges = MonitorRenderer.thermalEdges(TemperatureSnapshot(
                cpuTemp: cpu, gpuTemp: gpu, thermalState: state.rawValue))
            return [edges.cpu, edges.gpu]
        }
        // Every core busy on an M4 Pro: 105 °C, and nothing wrong.
        #expect(edges(cpu: 105, gpu: 83, state: .nominal) == [false, false])
        #expect(edges(cpu: 105, gpu: 104, state: .fair) == [false, false])
        #expect(edges(cpu: 105, gpu: 83, state: .serious) == [true, false])
        #expect(edges(cpu: 96, gpu: 104, state: .serious) == [true, true])
        #expect(edges(cpu: nil, gpu: nil, state: .critical) == [true, false])
    }

    @Test("A quota at a tenth or less is critical")
    func criticalQuota() {
        #expect(!MonitorRenderer.hasCriticalQuota(usage(quietFor: 3, quotaUsed: [41, 89])))
        #expect(MonitorRenderer.hasCriticalQuota(usage(quietFor: 3, quotaUsed: [41, 90])))
        #expect(MonitorRenderer.hasCriticalQuota(usage(quietFor: 3, quotaUsed: [100])))
        #expect(!MonitorRenderer.hasCriticalQuota(usage(quietFor: 3)))
    }

    // MARK: Headline

    private func split(_ text: String) -> (String, [MonitorRenderer.MessageBlock])? {
        MonitorRenderer.splitHeadline(renderer.messageBlocks(text))
            .map { ($0.headline, $0.rest) }
    }

    @Test("A message's opening sentence is its headline")
    func headline() throws {
        let chinese = try #require(split("测试全部通过。接下来更新文档，然后打包安装。"))
        #expect(chinese.0 == "测试全部通过")
        #expect(chinese.1 == [.prose("接下来更新文档，然后打包安装。", bullet: false)])

        let english = try #require(split("Deployment completed. All four services were pushed."))
        #expect(english.0 == "Deployment completed")
        #expect(english.1 == [.prose("All four services were pushed.", bullet: false)])

        // A question or an exclamation keeps its mark; a quotation its close.
        #expect(try #require(split("要现在提交吗？我还没跑测试。")).0 == "要现在提交吗？")
        #expect(try #require(split("他说“完成了。”然后就走了。")).0 == "他说“完成了。”")
    }

    @Test("A full stop inside a number or a name does not end the sentence")
    func headlineKeepsNumbersWhole() throws {
        let version = try #require(split("Released v1.4.7 in 3.5 s. Notes follow."))
        #expect(version.0 == "Released v1.4.7 in 3.5 s")
        #expect(version.1 == [.prose("Notes follow.", bullet: false)])
    }

    @Test("A paragraph with no sentence end is a headline whole; the rest follows untouched")
    func headlineWithoutTerminator() throws {
        let message = """
            已完成部署，四个服务全部推送到 main：

            - api-gateway
            - auth-service
            """
        let result = try #require(split(message))
        #expect(result.0 == "已完成部署，四个服务全部推送到 main：")
        #expect(result.1 == [
            .prose("api-gateway", bullet: true), .prose("auth-service", bullet: true),
        ])
    }

    @Test("A message that opens with a list or a table has no headline")
    func noHeadline() {
        #expect(split("- first\n- second") == nil)
        #expect(split("| a | b |\n|---|---|\n| 1 | 2 |") == nil)
        #expect(split("") == nil)
        #expect(split("。") == nil)
    }

    @Test("The small card's summary is the message's text, without its tables")
    func summary() {
        let blocks = renderer.messageBlocks("""
            Done with three things:

            - one
            - two

            | a | b |
            |---|---|
            | 1 | 2 |

            More below.
            """)
        #expect(MonitorRenderer.plainSummary(blocks)
                == "Done with three things: • one • two More below.")
    }

    // MARK: Disk

    @Test("Disk space is written the way Finder counts it")
    func diskFormat() {
        #expect(MonitorRenderer.formatDiskBytes(38_400_000_000) == "38.4 GB")
        #expect(MonitorRenderer.formatDiskBytes(412_300_000_000) == "412 GB")
        #expect(MonitorRenderer.formatDiskBytes(1_820_000_000_000) == "1.82 TB")
        #expect(MonitorRenderer.formatDiskBytes(0) == "0.0 GB")
    }

    @Test("What is left of the disk is a share of it, or unknown")
    func diskShare() {
        let half = SystemSnapshot(
            uptimeSeconds: 0, processCount: 0,
            diskTotalBytes: 1_000, diskFreeBytes: 250)
        #expect(half.diskFreePercent == 25)
        #expect(SystemSnapshot(uptimeSeconds: 0, processCount: 0).diskFreePercent == nil)
        #expect(SystemSnapshot(
            uptimeSeconds: 0, processCount: 0,
            diskTotalBytes: 0, diskFreeBytes: 0).diskFreePercent == nil)
        // Purgeable space can make "available" exceed the volume.
        #expect(SystemSnapshot(
            uptimeSeconds: 0, processCount: 0,
            diskTotalBytes: 100, diskFreeBytes: 130).diskFreePercent == 100)
        // The same thresholds as a quota: quiet until it is running out.
        #expect(Color.level(forRemaining: 41) == .normal)
        #expect(Color.level(forRemaining: 4) == .critical)
    }

    /// The system volume answers; this is the one call in the collector
    /// that had no test and no fallback but nil.
    @Test("The collector reports a disk with room on it no larger than the disk")
    func diskIsCollected() throws {
        let sys = SystemMetricsCollector().collectSystem()
        let total = try #require(sys.diskTotalBytes)
        let free = try #require(sys.diskFreeBytes)
        #expect(total > 0)
        #expect(free <= total + total / 10)
        #expect(sys.diskFreePercent != nil)
    }

    // MARK: Custom card on the large card

    @Test("The custom card's type grows with the card it is on")
    func customCardScales() {
        let output = "GUANGZHOU\nNO RAIN\nNOW 0"
        let small = CustomScriptTypography.layout(
            output: output, mode: .automatic, maxWidth: 234, availableHeight: 184)
        let large = CustomScriptTypography.layout(
            output: output, mode: .automatic, maxWidth: 491, availableHeight: 376,
            scale: 1.6)
        #expect(large.fontSize > small.fontSize)
        #expect(large.lines == small.lines)
        // A fixed size is a fixed size on its card, and larger on the larger.
        let fixedSmall = CustomScriptTypography.layout(
            output: output, mode: .medium, maxWidth: 234, availableHeight: 184)
        let fixedLarge = CustomScriptTypography.layout(
            output: output, mode: .medium, maxWidth: 491, availableHeight: 376,
            scale: 1.6)
        #expect(fixedSmall.fontSize == 22)
        #expect(fixedLarge.fontSize == 35)
    }
}
