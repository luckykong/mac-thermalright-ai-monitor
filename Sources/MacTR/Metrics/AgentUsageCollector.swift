// AgentUsageCollector.swift — Claude Code / Codex CLI usage collection
//
// Parses local session transcripts to report today's token usage and the
// agent's latest activity. No subprocess, no network:
//   Claude: ~/.claude/projects/<proj>/<session>.jsonl — per-message "usage"
//   Codex:  ~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl — "token_count" events
//
// Files are read incrementally (per-file byte offsets) so the steady-state
// cost per tick is a stat() per candidate file plus any appended bytes —
// full parses happen only on first scan and day rollover.

import Foundation
import Synchronization

// MARK: - Token accounting

/// Splits one request's raw `usage` record into the two halves the display
/// setting toggles between.
///
/// `fresh` is content the model had to be sent for the first time; `cached` is
/// context it re-read from the prompt cache. The distinction matters because
/// cache reads dominate any long agent session — they routinely account for
/// well over 90% of the input side — so a total that folds them in reads an
/// order of magnitude larger than the per-session numbers the CLIs report.
///
/// Cache *writes* count as fresh, not cached: they are new content being sent
/// for the first time and merely happen to be retained afterwards.
///
/// A free enum rather than methods on the collector so the arithmetic is
/// unit-testable without touching the filesystem.
enum AgentTokenSplit {

    struct Usage: Equatable, Sendable {
        var fresh: UInt64 = 0
        var cached: UInt64 = 0
        var output: UInt64 = 0

        /// The input figure to display; `cached` is folded in only when the
        /// user asked for it.
        func input(countingCached: Bool) -> UInt64 {
            countingCached ? fresh + cached : fresh
        }

        static func + (lhs: Usage, rhs: Usage) -> Usage {
            Usage(fresh: lhs.fresh + rhs.fresh,
                  cached: lhs.cached + rhs.cached,
                  output: lhs.output + rhs.output)
        }

        static func += (lhs: inout Usage, rhs: Usage) { lhs = lhs + rhs }
    }

    /// Claude's `message.usage`. The three input fields are disjoint:
    /// `input_tokens` excludes both cache figures.
    static func claude(_ usage: [String: Any]) -> Usage {
        Usage(
            fresh: uint(usage["input_tokens"])
                + uint(usage["cache_creation_input_tokens"]),
            cached: uint(usage["cache_read_input_tokens"]),
            output: uint(usage["output_tokens"]))
    }

    /// Codex's `info.last_token_usage`. Unlike Claude, `input_tokens` already
    /// CONTAINS `cached_input_tokens`, so the fresh half is the difference;
    /// `cache_write_input_tokens` sits outside it and is added back.
    static func codex(_ usage: [String: Any]) -> Usage {
        let input = uint(usage["input_tokens"])
        // Clamped: the subtraction is on UInt64, and a malformed record where
        // the cached count exceeds the total would otherwise trap.
        let cached = min(uint(usage["cached_input_tokens"]), input)
        return Usage(
            fresh: input - cached + uint(usage["cache_write_input_tokens"]),
            cached: cached,
            output: uint(usage["output_tokens"]))
    }

    private static func uint(_ v: Any?) -> UInt64 {
        (v as? NSNumber)?.uint64Value ?? 0
    }
}

// MARK: - Data Structures

/// One rate-limit window: how much of it is spent and when it rolls over.
/// Both Claude and Codex can report a 5-hour and a 7-day window at once,
/// though Codex sometimes reports only one — e.g. while its 5-hour cap is
/// suspended, only the 7-day figure is populated.
struct QuotaWindow: Sendable, Equatable {
    /// Short, language-neutral name rendered beside the percentage ("5h", "7d").
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    /// The window's length, when known — lets `rolledForward(now:)` project a
    /// stale reading past its boundary. nil for windows that never need
    /// projecting (currently: Claude's, which come from a live poll instead of
    /// an opportunistic transcript read — see `ClaudeUsageFetcher`).
    let windowMinutes: Int?

    init(label: String, usedPercent: Double, resetsAt: Date?, windowMinutes: Int? = nil) {
        self.label = label
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.windowMinutes = windowMinutes
    }

    /// A window whose reset time has already passed is provably stale — the
    /// real utilisation rolled over to near zero — so it is dropped rather
    /// than shown as a confident number.
    var isExpired: Bool {
        guard let resetsAt else { return false }
        return resetsAt < Date()
    }

    /// "5h" / "7d" from a window length in minutes.
    static func label(minutes: Int) -> String {
        if minutes >= 1440, minutes % 1440 == 0 { return "\(minutes / 1440)d" }
        if minutes >= 60, minutes % 60 == 0 { return "\(minutes / 60)h" }
        return "\(minutes)m"
    }

    /// Parses one Codex `primary`/`secondary` rate-limit block. `window_minutes`
    /// is required — it is both the label source and the sort key
    /// `codexWindows(from:)` uses to order windows shortest-first — so a block
    /// missing it is dropped rather than shown unlabeled.
    static func fromCodexBlock(_ block: [String: Any]) -> (minutes: Int, window: QuotaWindow)? {
        guard let used = (block["used_percent"] as? NSNumber)?.doubleValue,
              let minutes = (block["window_minutes"] as? NSNumber)?.intValue
        else { return nil }
        let resets = (block["resets_at"] as? NSNumber)
            .map { Date(timeIntervalSince1970: $0.doubleValue) }
        return (minutes, QuotaWindow(
            label: label(minutes: minutes), usedPercent: used, resetsAt: resets,
            windowMinutes: minutes))
    }

    /// Codex tags every `rate_limits` block with the pool it describes.
    /// `limit_id == "codex"` is the account-wide pool the subscription pays
    /// for; versions before the field existed reported that pool alone, so a
    /// missing id counts as it too. Anything else is a model-specific side
    /// pool — `codex_bengalfox` / "GPT-5.3-Codex-Spark" so far, drawn on by
    /// guardian subagent sessions — which reports its own 5-hour and 7-day
    /// windows at 0% used, on plans that have no 5-hour window at all. Taking
    /// whichever reading was newest let that pool win, and the card sat at
    /// 100% remaining while the real pool was 38% spent.
    static func isCodexAccountPool(_ rateLimits: [String: Any]) -> Bool {
        // Absent: a Codex from before the field existed, account pool only.
        guard let raw = rateLimits["limit_id"] else { return true }
        // Present but not a string (JSON null arrives as NSNull): an unknown
        // pool, not the account one.
        guard let id = raw as? String else { return false }
        return id == "codex"
    }

    /// Pro-tier plans (`plan_type` "pro", "prolite") have no 5-hour cap; Plus
    /// ("plus") still does. A block shorter than a day is dropped for them
    /// even if reported, so the card shows the weekly limit alone. An absent
    /// or unknown plan keeps whatever the reading carries.
    static func codexPlanHasShortWindow(_ planType: String?) -> Bool {
        guard let planType else { return true }
        return !planType.lowercased().hasPrefix("pro")
    }

    /// Parses a Codex `rate_limits` object into its windows, ordered
    /// shortest-first (5h before 7d) regardless of which JSON key — `primary`
    /// or `secondary` — reported which duration. Codex has been observed
    /// flipping this depending on which caps are active on the account: while
    /// the 5-hour cap was suspended, `primary` reported the 7-day figure
    /// alone and `secondary` was absent. Side pools yield nothing, and Pro
    /// plans keep only windows of a day or longer (see above).
    static func codexWindows(from rateLimits: [String: Any]) -> [QuotaWindow] {
        guard isCodexAccountPool(rateLimits) else { return [] }
        let keepShort = codexPlanHasShortWindow(rateLimits["plan_type"] as? String)
        return ["primary", "secondary"]
            .compactMap { rateLimits[$0] as? [String: Any] }
            .compactMap(fromCodexBlock)
            .filter { keepShort || $0.minutes >= 1440 }
            .sorted { $0.minutes < $1.minutes }
            .map(\.window)
    }

    /// Once `resetsAt` has passed, projects forward to the rolling-window
    /// boundary that currently covers `now` and assumes zero usage in it,
    /// instead of going stale. Codex's quota is only observed when it
    /// actually runs (see `AgentUsageCollector.updateCodexQuota`) — without
    /// this, any idle stretch longer than the window's length would blank the
    /// bar entirely rather than show the (very likely correct) empty quota.
    /// A no-op when the window isn't expired or its length is unknown.
    func rolledForward(now: Date = Date()) -> QuotaWindow {
        guard let resetsAt, resetsAt < now,
              let windowMinutes, windowMinutes > 0
        else { return self }
        let windowSeconds = TimeInterval(windowMinutes) * 60
        let cycles = (now.timeIntervalSince(resetsAt) / windowSeconds).rounded(.up)
        return QuotaWindow(
            label: label, usedPercent: 0,
            resetsAt: resetsAt.addingTimeInterval(cycles * windowSeconds),
            windowMinutes: windowMinutes)
    }
}

/// Where a session's latest turn stands, read off the end of its transcript.
enum TurnPhase: Equatable, Sendable {
    /// The agent's last word was to the user, or it is asking for approval.
    case awaitingUser
    /// A tool call has gone out and its result has not come back.
    case toolRunning
    /// Mid-turn with nothing outstanding: the model is writing its next step.
    case generating
    /// Nothing is owed by either side — the user stopped the turn, or there
    /// has been no turn.
    case stopped

    /// How long the transcript may go unwritten in this phase and the agent
    /// still be taken to be working.
    ///
    /// It was 90 seconds whatever the phase, and a transcript says nothing
    /// while a command runs — so the card went back to "idle" a minute and a
    /// half into every build and every test run. A call that is still out is
    /// now believed for half an hour. Between steps there is only the model
    /// to wait for, which a long think keeps quiet for minutes, not tens of
    /// them.
    var workingLimit: Int {
        switch self {
        case .toolRunning: 1800
        case .generating: 300
        case .awaitingUser, .stopped: 0
        }
    }

    /// An unanswered reply stops asking after a quarter of an hour: a session
    /// left overnight should not be amber all the next day.
    static let waitingLimit = 900

    func isWorking(quietFor seconds: Int) -> Bool {
        seconds < workingLimit
    }

    func isWaiting(quietFor seconds: Int) -> Bool {
        self == .awaitingUser && seconds < Self.waitingLimit
    }
}

/// What the end of one session's transcript says.
struct SessionReading {
    var project: String?
    var activity: String?
    var phase = TurnPhase.stopped
    var step: (current: Int, total: Int, text: String)?
}

struct AgentUsage: Sendable {
    let available: Bool             // data directory exists at all
    /// Already resolved for display: cache-read tokens are folded in or left
    /// out according to the user's "count cached tokens" preference. Cache
    /// writes always count — they are new content, not re-read context.
    let todayInputTokens: UInt64
    let todayOutputTokens: UInt64
    let secondsSinceActive: Int?    // nil = no session today
    let project: String?            // cwd basename of most recent session
    let activity: String?           // latest tool call / message summary
    /// Rate-limit windows, newest reading first. Empty when unavailable.
    let quotaWindows: [QuotaWindow]
    let needsAttention: Bool        // turn just finished — flash the card
    let isWorking: Bool             // actively running a turn — breathing edge
    /// The agent's last word was to the user, recently, and has had no
    /// answer. Outlasts `needsAttention`, which is only the first ten seconds
    /// of it: once the flash was over the card used to look exactly like one
    /// that had been idle all day.
    let isWaiting: Bool
    let stepCurrent: Int?           // active plan step (1-based); nil = no plan
    let stepTotal: Int?             // total plan steps
    let stepText: String?           // description of the active step
    /// Which accounting produced the totals above. Carried to the renderer so
    /// the panel can say so: the same label over numbers an order of magnitude
    /// apart is otherwise indistinguishable.
    let countsCachedTokens: Bool
    /// Sessions of this agent, besides the one shown, that are working or
    /// waiting right now — and how many of those are waiting.
    let otherSessions: Int
    let otherSessionsWaiting: Int
    var todayTotalTokens: UInt64 { todayInputTokens + todayOutputTokens }

    /// How long an agent is quiet before the panel stops giving it the two
    /// large cards. See `LayoutMode`.
    static let dormantAfter = 1800

    /// Nothing going on, and nothing has been for `dormantAfter`.
    var isDormant: Bool {
        guard available else { return true }
        if isWorking || isWaiting || needsAttention { return false }
        return (secondsSinceActive ?? .max) >= Self.dormantAfter
    }

    init(available: Bool, todayInputTokens: UInt64, todayOutputTokens: UInt64,
         secondsSinceActive: Int?, project: String?, activity: String?,
         quotaWindows: [QuotaWindow] = [],
         needsAttention: Bool = false, isWorking: Bool = false,
         isWaiting: Bool = false,
         stepCurrent: Int? = nil, stepTotal: Int? = nil, stepText: String? = nil,
         countsCachedTokens: Bool = true,
         otherSessions: Int = 0, otherSessionsWaiting: Int = 0) {
        self.available = available
        self.todayInputTokens = todayInputTokens
        self.todayOutputTokens = todayOutputTokens
        self.secondsSinceActive = secondsSinceActive
        self.project = project
        self.activity = activity
        self.quotaWindows = quotaWindows.filter { !$0.isExpired }
        self.needsAttention = needsAttention
        self.isWorking = isWorking
        self.isWaiting = isWaiting || needsAttention
        self.stepCurrent = stepCurrent
        self.stepTotal = stepTotal
        self.stepText = stepText
        self.countsCachedTokens = countsCachedTokens
        self.otherSessions = max(otherSessions, 0)
        self.otherSessionsWaiting = min(max(otherSessionsWaiting, 0), max(otherSessions, 0))
    }
}

struct AgentsSnapshot: Sendable {
    let claude: AgentUsage
    let codex: AgentUsage

    /// Either agent's card is moving — its edge breathing while it works, or
    /// the whole card blinking as it finishes. The one state worth a full
    /// animation frame rate.
    var isBusy: Bool {
        claude.isWorking || claude.needsAttention
            || codex.isWorking || codex.needsAttention
    }

    /// Neither agent has had anything going on for half an hour.
    var isDormant: Bool { claude.isDormant && codex.isDormant }
}

// MARK: - Collector

final class AgentUsageCollector: @unchecked Sendable {

    private let fm = FileManager.default
    private let home: String

    /// `home` is injectable so a test can lay out a fake `~/.codex/sessions`
    /// tree; production reads the real one. A test that lays out Claude
    /// sessions passes no quota fetcher: the real one reads the keychain and
    /// asks Anthropic.
    init(
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        claudeQuota: ClaudeUsageFetcher? = ClaudeUsageFetcher()
    ) {
        self.home = home
        self.claudeQuota = claudeQuota
    }

    private let claudeQuota: ClaudeUsageFetcher?

    // Incremental state, reset on day rollover
    private var dayKey = ""
    private var todayStartISO = ""      // lexical threshold for ISO8601 "Z" timestamps
    private var claudeOffsets: [String: UInt64] = [:]
    /// Reset at midnight. Capped as a safety net only: an always-on process
    /// should not hold a set that grows without any ceiling, even though
    /// reaching this one would take a six-figure message count in a single day.
    private static let maxSeenIDs = 200_000
    private var claudeSeenIDs: Set<String> = []
    private var claudeSeenIDsOverflowed = false
    /// Ceiling on how many of today's session files are read per cycle. There is
    /// no bound on how many project directories `~/.claude/projects` accumulates,
    /// and this runs every few seconds for as long as the app is up.
    ///
    /// Deliberately not a directory-mtime prefilter: appending to a JSONL does
    /// not touch its parent directory's mtime, so that test would skip exactly
    /// the projects being written to right now.
    private static let maxScannedFiles = 200
    /// See `updateCodexQuota`: the walk normally stops after a handful of
    /// files, so the file cap is a safety net; the byte budget bounds the one
    /// case where it cannot stop early (no account reading anywhere yet).
    private static let maxQuotaScanFiles = 2000
    private static let maxQuotaFileBytes = 16 * 1024 * 1024
    private static let maxQuotaScanBytes = 64 * 1024 * 1024
    private var claudeScanOverflowed = false
    private var codexScanOverflowed = false
    /// Both halves are always accumulated, so flipping `countsCachedTokens`
    /// takes effect on the next tick without re-reading a single transcript.
    private var claudeTokens = AgentTokenSplit.Usage()
    private var codexOffsets: [String: UInt64] = [:]
    private var codexTokens = AgentTokenSplit.Usage()

    /// Whether cache-read tokens are folded into the displayed input total.
    /// Written from the settings thread, read on the metrics queue.
    private let countCachedTokensFlag = Atomic<Bool>(true)

    var countsCachedTokens: Bool {
        get { countCachedTokensFlag.load(ordering: .acquiring) }
        set { countCachedTokensFlag.store(newValue, ordering: .releasing) }
    }

    // Attention edge tracking — flash only for the first N seconds after the
    // waiting/done state appears, not for as long as it persists
    private let flashDuration: TimeInterval = 10

    /// What is remembered about an agent's sessions between two collections.
    private struct SessionTracker {
        /// The last reading of each session that could be live, good for as
        /// long as the file has not changed. Without it every tick parsed
        /// the last quarter-megabyte of the transcript again to learn what
        /// it learned eight seconds earlier.
        var readings: [String: (mtime: Date, size: UInt64, reading: SessionReading)] = [:]
        /// When each session that is waiting was first seen to be.
        var waitingSince: [String: Date] = [:]
    }
    private var claudeSessions = SessionTracker()
    private var codexSessions = SessionTracker()
    /// Whether a Codex rollout is a subagent's, by path. It is written in the
    /// file's first line and never changes.
    private var codexSubagent: [String: Bool] = [:]

    /// A session modified this recently may still have a call out — the
    /// longest any phase is believed for.
    private static let liveWindow = TimeInterval(TurnPhase.toolRunning.workingLimit)
    /// How many recent sessions per agent are looked at for one that is live.
    private static let maxLiveSessions = 4

    /// The last thing Claude said, when it was said further back than the
    /// tail `claudeActivity` reads. `verifiedSize` is how far into the file
    /// that answer is known to hold: nothing Claude said lies between the
    /// message and that offset. A later look only has to read what has been
    /// written since.
    private struct ClaudeEarlierMessage {
        let path: String
        var verifiedSize: UInt64
        var project: String?
        var message: String?
    }
    private var claudeEarlierMessages: [String: ClaudeEarlierMessage] = [:]
    private static let claudeTailBytes = 256 * 1024
    /// How far back the first look goes. Tool results with screenshots in
    /// them run past a megabyte a line, and a turn can hold several.
    private static let claudeEarlierMessageBytes = 8 * 1024 * 1024

    // Last-known Codex quota (account-global), as read — NOT projected forward;
    // that happens per-tick in collectCodex via rolledForward(). The full
    // rate-limit block appears only occasionally and the newest reading may be
    // in a different file than the active one, so we track the newest-by-
    // timestamp across recent files and cache it. Codex reports up to two
    // windows (`primary`/`secondary`, keyed here by their own window_minutes
    // rather than that JSON key — see updateCodexQuota).
    private var codexQuotaCache: [QuotaWindow] = []
    private var codexQuotaTS = ""            // newest reading's timestamp seen so far
    private var codexQuotaDate = Date.distantPast  // the same instant, for mtime cut-offs
    /// Rollouts that yielded no usable account reading, keyed by path with the
    /// mtime and size seen. An unchanged file cannot answer differently, so it
    /// is skipped until it changes; entries drop out with the scan's window.
    private var codexQuotaRejected: [String: (mtime: Date, size: UInt64)] = [:]
    private var codexQuotaLastScan: Date?

    func collect() -> AgentsSnapshot {
        rolloverIfNeeded()
        // Read once per snapshot and pass it down. The flag is written from the
        // settings thread, so re-reading it per column could straddle a toggle
        // and emit a frame where one agent is badged and the other is not, or
        // where a column's badge names a different accounting than the number
        // beside it.
        let countingCached = countsCachedTokens
        return AgentsSnapshot(
            claude: collectClaude(countingCached: countingCached),
            codex: collectCodex(countingCached: countingCached))
    }

    /// Reset accumulators at local midnight. Timestamps in both formats are
    /// UTC ISO8601 ("...Z"), so "today" = lexical compare against the local
    /// midnight rendered in UTC.
    private func rolloverIfNeeded() {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let key = df.string(from: Date())
        guard key != dayKey else { return }
        dayKey = key

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        todayStartISO = iso.string(from: Calendar.current.startOfDay(for: Date()))

        claudeOffsets = [:]; claudeSeenIDs = []; claudeTokens = .init()
        claudeSeenIDsOverflowed = false
        claudeScanOverflowed = false
        codexScanOverflowed = false
        codexOffsets = [:]; codexTokens = .init()
        codexSubagent = [:]
    }

    // MARK: - Claude

    private struct SessionFile {
        let path: String
        let mtime: Date
        let size: UInt64
    }

    private struct ScannedSessions {
        /// Newest first, never longer than the limit passed to `scanSessions`.
        var files: [SessionFile] = []
        /// Newest session of any day — drives the activity/project display, so
        /// the column isn't blank on a day with no runs yet.
        var latestPath: String?
        var latestMtime = Date.distantPast
        var latestSize: UInt64 = 0
        /// More of today's files existed than the limit allowed.
        var overflowed = false
    }

    /// One pass over `dirs`, keeping only the newest `limit` files modified
    /// since `todayStart`.
    ///
    /// Attributes come from the directory enumeration's prefetch rather than a
    /// separate `attributesOfItem` per file, and the result array is capped as
    /// it is built instead of being collected in full and trimmed afterwards.
    /// Both matter only for a home directory with a very large number of
    /// sessions, which is exactly the case that had no ceiling at all.
    private func scanSessions(
        dirs: [String], todayStart: Date, limit: Int
    ) -> ScannedSessions {
        var result = ScannedSessions()
        result.files.reserveCapacity(min(limit, 64))
        var todayCount = 0

        for dir in dirs {
            let contents = try? fm.contentsOfDirectory(
                at: URL(fileURLWithPath: dir),
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles])
            for url in contents ?? [] {
                guard url.pathExtension == "jsonl" else { continue }
                guard let values = try? url.resourceValues(
                        forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let mtime = values.contentModificationDate
                else { continue }

                if mtime > result.latestMtime {
                    result.latestMtime = mtime
                    result.latestPath = url.path
                    result.latestSize = UInt64(values.fileSize ?? 0)
                }

                guard mtime >= todayStart else { continue }
                todayCount += 1
                let entry = SessionFile(
                    path: url.path, mtime: mtime,
                    size: UInt64(values.fileSize ?? 0))

                if result.files.count < limit {
                    result.files.append(entry)
                    if result.files.count == limit {
                        result.files.sort { $0.mtime > $1.mtime }
                    }
                } else if let oldest = result.files.last, entry.mtime > oldest.mtime {
                    // Sorted newest-first from here on, so the tail is the one
                    // to drop and the newcomer bubbles up to its place.
                    result.files[result.files.count - 1] = entry
                    var i = result.files.count - 1
                    while i > 0, result.files[i].mtime > result.files[i - 1].mtime {
                        result.files.swapAt(i, i - 1)
                        i -= 1
                    }
                }
            }
        }
        if result.files.count < limit { result.files.sort { $0.mtime > $1.mtime } }
        result.overflowed = todayCount > limit
        return result
    }

    // MARK: - Which session a card shows
    //
    // There is one card per agent and there may be several sessions of it
    // open. The card used to show whichever file was written last, so with
    // two sessions it flipped between them every few seconds and a session
    // that had finished and was waiting for an answer was hidden behind one
    // that was still chattering.
    //
    // Now every session that could be live is read, and the card shows the
    // one that most needs looking at: one waiting for you, else one working,
    // else the most recent. The rest are counted.

    /// How far back a session file may have last been written and still be
    /// read: the start of today, for the token totals — or a little before
    /// it, in the first half hour of the day, so that a session that went
    /// quiet at 23:50 is still one of the live ones at 00:05. Its lines are
    /// yesterday's and are not counted; each is dated.
    private func scanStart(now: Date = Date()) -> Date {
        min(Calendar.current.startOfDay(for: now),
            now.addingTimeInterval(-Self.liveWindow))
    }

    private struct LiveSession {
        let file: SessionFile
        let reading: SessionReading
        /// Seconds since the transcript was last written.
        let quiet: Int

        var working: Bool { reading.phase.isWorking(quietFor: quiet) }
        var waiting: Bool { reading.phase.isWaiting(quietFor: quiet) }
    }

    private struct SessionPick {
        var shown: LiveSession?
        /// The shown session has only just started waiting.
        var flashing = false
        var others = 0
        var othersWaiting = 0
    }

    /// The sessions worth reading, newest first: those written within
    /// `liveWindow`, or failing any, the most recent one of all so that the
    /// card is not blank on a day with no runs yet.
    private func liveCandidates(
        _ scan: ScannedSessions, now: Date,
        accepting: (String) -> Bool = { _ in true }
    ) -> [SessionFile] {
        var list: [SessionFile] = []
        for file in scan.files {
            guard now.timeIntervalSince(file.mtime) < Self.liveWindow else { break }
            guard accepting(file.path) else { continue }
            list.append(file)
            if list.count == Self.maxLiveSessions { break }
        }
        if !list.isEmpty { return list }
        if let recent = scan.files.first(where: { accepting($0.path) }) {
            return [recent]
        }
        if let path = scan.latestPath {
            return [SessionFile(
                path: path, mtime: scan.latestMtime, size: scan.latestSize)]
        }
        return []
    }

    private func pickSession(
        among candidates: [SessionFile],
        tracker: inout SessionTracker,
        now: Date,
        read: (String) -> SessionReading
    ) -> SessionPick {
        var readings: [String: (mtime: Date, size: UInt64, reading: SessionReading)] = [:]
        var live: [LiveSession] = []
        for file in candidates {
            let reading: SessionReading
            if let known = tracker.readings[file.path],
               known.mtime == file.mtime, known.size == file.size
            {
                reading = known.reading
            } else {
                reading = read(file.path)
            }
            readings[file.path] = (file.mtime, file.size, reading)
            live.append(LiveSession(
                file: file, reading: reading,
                quiet: max(0, Int(now.timeIntervalSince(file.mtime)))))
        }
        tracker.readings = readings

        // A rising edge starts the ten-second flash; afterwards the session
        // may go on waiting, but the card holds still.
        var waitingSince: [String: Date] = [:]
        for session in live where session.waiting {
            waitingSince[session.file.path] =
                tracker.waitingSince[session.file.path] ?? now
        }
        tracker.waitingSince = waitingSince

        func rank(_ session: LiveSession) -> Int {
            session.waiting ? 2 : (session.working ? 1 : 0)
        }
        var pick = SessionPick()
        // `live` is newest first, and between equals the newer wins.
        guard let shown = live.enumerated().max(by: { a, b in
            rank(a.element) != rank(b.element)
                ? rank(a.element) < rank(b.element)
                : a.offset > b.offset
        }) else { return pick }
        pick.shown = shown.element
        if shown.element.waiting, let since = waitingSince[shown.element.file.path] {
            pick.flashing = now.timeIntervalSince(since) < flashDuration
        }
        for (offset, session) in live.enumerated() where offset != shown.offset {
            if session.waiting {
                pick.others += 1
                pick.othersWaiting += 1
            } else if session.working {
                pick.others += 1
            }
        }
        return pick
    }

    private func collectClaude(countingCached: Bool) -> AgentUsage {
        let root = home + "/.claude/projects"
        guard fm.fileExists(atPath: root) else {
            return AgentUsage(available: false, todayInputTokens: 0, todayOutputTokens: 0,
                              secondsSinceActive: nil, project: nil, activity: nil)
        }

        let projectDirs = ((try? fm.contentsOfDirectory(atPath: root)) ?? [])
            .map { root + "/" + $0 }
        let scan = scanSessions(
            dirs: projectDirs, todayStart: scanStart(), limit: Self.maxScannedFiles)

        if scan.overflowed, !claudeScanOverflowed {
            claudeScanOverflowed = true
            log("[Agents] More than \(Self.maxScannedFiles) Claude session files"
                + " modified today; reading only the most recent ones.")
        }
        for entry in scan.files {
            consumeNewLines(path: entry.path, size: entry.size, offsets: &claudeOffsets,
                            prefilter: "\"type\":\"assistant\"") { line in
                self.accumulateClaudeLine(line)
            }
        }

        let now = Date()
        let candidates = liveCandidates(scan, now: now)
        let pick = pickSession(
            among: candidates, tracker: &claudeSessions, now: now
        ) { self.claudeActivity(path: $0) }
        // The look further back is remembered per session, for the sessions
        // still in the running.
        let paths = Set(candidates.map(\.path))
        claudeEarlierMessages = claudeEarlierMessages.filter { paths.contains($0.key) }

        return usage(
            from: pick, tokens: claudeTokens, countingCached: countingCached,
            quotaWindows: claudeQuota?.windows() ?? [])
    }

    /// One card's worth of an agent: its token totals, and the session
    /// `pick` settled on.
    private func usage(
        from pick: SessionPick,
        tokens: AgentTokenSplit.Usage,
        countingCached: Bool,
        quotaWindows: [QuotaWindow]
    ) -> AgentUsage {
        let shown = pick.shown
        let waiting = shown?.waiting ?? false
        let step = shown?.reading.step
        return AgentUsage(
            available: true,
            todayInputTokens: tokens.input(countingCached: countingCached),
            todayOutputTokens: tokens.output,
            secondsSinceActive: shown?.quiet,
            project: shown?.reading.project,
            activity: shown?.reading.activity,
            quotaWindows: quotaWindows,
            needsAttention: waiting && pick.flashing,
            isWorking: shown?.working ?? false,
            isWaiting: waiting,
            stepCurrent: step?.current, stepTotal: step?.total,
            stepText: step?.text,
            countsCachedTokens: countingCached,
            otherSessions: pick.others,
            otherSessionsWaiting: pick.othersWaiting)
    }

    private func accumulateClaudeLine(_ line: String) {
        guard let obj = parseJSON(line),
              obj["type"] as? String == "assistant",
              let ts = obj["timestamp"] as? String, ts >= todayStartISO,
              let msg = obj["message"] as? [String: Any],
              let usage = msg["usage"] as? [String: Any]
        else { return }
        // Dedupe: continued/forked sessions copy earlier entries into new files
        if let id = msg["id"] as? String {
            if claudeSeenIDs.count >= Self.maxSeenIDs {
                if !claudeSeenIDsOverflowed {
                    claudeSeenIDsOverflowed = true
                    log("[Agents] Claude dedupe set reached \(Self.maxSeenIDs) ids;"
                        + " duplicates may be double-counted until midnight.")
                }
            } else if !claudeSeenIDs.insert(id).inserted {
                return
            }
        }
        claudeTokens += AgentTokenSplit.claude(usage)
    }

    /// From the tail of the most recent session: project, the last thing Claude SAID
    /// (its latest text block, markdown preserved — never tool calls), the flash state,
    /// and TodoWrite plan progress.
    /// The phase is decided by the LAST significant main-chain entry —
    ///   assistant text-only   → turn ended, Claude is waiting for the user
    ///   assistant tool_use    → a call is out
    ///   a tool result         → Claude is writing its next step
    ///   a user-typed message  → the same: the user has answered
    ///   "[Request interrupted" → the user stopped the turn
    private func claudeActivity(path: String) -> SessionReading {
        var project: String?
        var message: String?
        var phase = TurnPhase.stopped
        var stateDetermined = false
        var crossedUserTurn = false   // scanned past a real user message → older todos are stale
        var step: (Int, Int, String)?
        for line in tailLines(path: path, maxBytes: Self.claudeTailBytes).reversed() {
            let isAssistant = line.contains("\"type\":\"assistant\"")
            let isUser = line.contains("\"type\":\"user\"")
            guard isAssistant || isUser, let obj = parseJSON(line) else { continue }
            // Subagent side chains don't reflect the main conversation state
            if obj["isSidechain"] as? Bool == true { continue }

            if isUser, obj["type"] as? String == "user" {
                // A real user message (not a tool_result) is a turn boundary: a
                // TodoWrite older than it belongs to a finished request → stale.
                if isRealUserMessage(obj) { crossedUserTurn = true }
                if !stateDetermined {
                    // Esc leaves a user line saying so, and nothing after it:
                    // read as a prompt it kept the card "working" on a turn
                    // nobody was running.
                    phase = Self.isInterruption(obj) ? .stopped : .generating
                    stateDetermined = true
                }
                continue
            }

            guard obj["type"] as? String == "assistant",
                  let msg = obj["message"] as? [String: Any]
            else { continue }
            if project == nil, let cwd = obj["cwd"] as? String {
                project = (cwd as NSString).lastPathComponent
            }
            var sawToolUse = false
            if let content = msg["content"] as? [[String: Any]] {
                for block in content {
                    switch block["type"] as? String {
                    case "tool_use":
                        sawToolUse = true
                        // TodoWrite from the CURRENT turn only (before any user boundary)
                        if step == nil, !crossedUserTurn,
                           block["name"] as? String == "TodoWrite",
                           let input = block["input"] as? [String: Any],
                           let todos = input["todos"] as? [[String: Any]] {
                            step = parseClaudeTodos(todos)
                        }
                    case "text":
                        // The message Claude spoke — markdown preserved for table layout
                        if message == nil {
                            let t = cleanMultiline(block["text"] as? String ?? "")
                            if !t.isEmpty { message = t }
                        }
                    default:
                        break
                    }
                }
            }
            if !stateDetermined {
                // A text-only final message is the end of the turn: your turn.
                phase = sawToolUse ? .toolRunning : .awaitingUser
                stateDetermined = true
            }
            // Stop once the message + state are known and the step is either found
            // or can no longer appear (we've passed the current user turn)
            if message != nil && stateDetermined && (step != nil || crossedUserTurn) { break }
        }

        // The tail can hold nothing Claude said: a long run of tool calls
        // says nothing, and one tool result with an image in it is a line of
        // a megabyte or more — four times the tail. The card then showed a
        // session that was hard at work as an empty one. Look further back
        // for the last words, once, and afterwards only through what is new.
        if message == nil {
            let earlier = claudeEarlierMessage(path: path)
            message = earlier.message
            if project == nil { project = earlier.project }
        } else {
            claudeEarlierMessages[path] = nil
        }
        return SessionReading(
            project: project, activity: message, phase: phase,
            step: step.map { (current: $0.0, total: $0.1, text: $0.2) })
    }

    /// The line Claude Code writes in the user's name when a turn is stopped
    /// with Esc: "[Request interrupted by user]", or "… for tool use]".
    static func isInterruption(_ obj: [String: Any]) -> Bool {
        guard let message = obj["message"] as? [String: Any] else { return false }
        let marker = "[Request interrupted by user"
        if let text = message["content"] as? String {
            return text.hasPrefix(marker)
        }
        guard let content = message["content"] as? [[String: Any]] else { return false }
        return content.contains {
            ($0["type"] as? String) == "text"
                && (($0["text"] as? String) ?? "").hasPrefix(marker)
        }
    }

    private func claudeEarlierMessage(path: String) -> (project: String?, message: String?) {
        let size = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size]
            as? NSNumber)?.uint64Value ?? 0
        var known = claudeEarlierMessages[path]
        if size < (known?.verifiedSize ?? 0) { known = nil }

        // Everything written since the last look is inside the tail that was
        // just read and found silent: the answer stands.
        let unread = size - (known?.verifiedSize ?? 0)
        if known == nil || unread > UInt64(Self.claudeTailBytes / 2) {
            var foundProject: String?
            var foundMessage: String?
            let window = known == nil
                ? Self.claudeEarlierMessageBytes
                : Int(min(unread, UInt64(Self.claudeEarlierMessageBytes)))
                    + Self.claudeTailBytes
            _ = newestMatchingLine(
                path: path, maxBytes: window,
                containing: "\"type\":\"assistant\""
            ) { line in
                guard let obj = parseJSON(line),
                      obj["isSidechain"] as? Bool != true,
                      obj["type"] as? String == "assistant",
                      let msg = obj["message"] as? [String: Any],
                      let content = msg["content"] as? [[String: Any]]
                else { return false }
                for block in content where block["type"] as? String == "text" {
                    let text = cleanMultiline(block["text"] as? String ?? "")
                    guard !text.isEmpty else { continue }
                    foundMessage = text
                    foundProject = (obj["cwd"] as? String)
                        .map { ($0 as NSString).lastPathComponent }
                    return true
                }
                return false
            }
            if foundMessage != nil || known == nil {
                known = ClaudeEarlierMessage(
                    path: path, verifiedSize: size,
                    project: foundProject, message: foundMessage)
            }
        }
        known?.verifiedSize = size
        claudeEarlierMessages[path] = known
        return (known?.project, known?.message)
    }

    /// A real user request, as opposed to a tool_result the harness feeds back mid-turn.
    private func isRealUserMessage(_ obj: [String: Any]) -> Bool {
        guard let msg = obj["message"] as? [String: Any] else { return false }
        if msg["content"] is String { return true }
        if let content = msg["content"] as? [[String: Any]] {
            return content.contains { ($0["type"] as? String) != "tool_result" }
        }
        return false
    }

    /// Claude TodoWrite todos → (currentStep, totalSteps, text). Same rule as Codex.
    private func parseClaudeTodos(_ todos: [[String: Any]]) -> (Int, Int, String)? {
        let items = todos.compactMap { t -> (text: String, status: String)? in
            guard let content = t["content"] as? String,
                  let status = t["status"] as? String else { return nil }
            let active = t["activeForm"] as? String
            return (status == "in_progress" ? (active ?? content) : content, status)
        }
        guard !items.isEmpty else { return nil }
        let total = items.count
        if let i = items.firstIndex(where: { $0.status == "in_progress" }) {
            return (i + 1, total, clean(items[i].text))
        }
        if let i = items.firstIndex(where: { $0.status != "completed" }) {
            return (i + 1, total, clean(items[i].text))
        }
        return (total, total, clean(items.last?.text ?? ""))
    }

    // MARK: - Codex

    private func collectCodex(countingCached: Bool) -> AgentUsage {
        let root = home + "/.codex/sessions"
        guard fm.fileExists(atPath: root) else {
            return AgentUsage(available: false, todayInputTokens: 0, todayOutputTokens: 0,
                              secondsSinceActive: nil, project: nil, activity: nil)
        }

        // Session dirs are keyed by START date. Scan a rolling window of recent
        // days: today+yesterday for token counting (a session can span midnight),
        // plus older days only to locate the most recent session for the
        // activity/quota display when nothing has run today.
        let dirs = codexSessionDirs(root: root, daysBack: 14)

        // Bounded the same way as Claude's. The fourteen-day window already caps
        // how many directories are visited, but not how many sessions a single
        // day may hold.
        let scan = scanSessions(
            dirs: dirs, todayStart: scanStart(), limit: Self.maxScannedFiles)

        if scan.overflowed, !codexScanOverflowed {
            codexScanOverflowed = true
            log("[Agents] More than \(Self.maxScannedFiles) Codex session files"
                + " modified today; reading only the most recent ones.")
        }
        for entry in scan.files {
            consumeNewLines(path: entry.path, size: entry.size, offsets: &codexOffsets,
                            prefilter: "\"token_count\"") { line in
                self.accumulateCodexLine(line)
            }
        }

        // Quota is account-global: the newest reading may live in a DIFFERENT session
        // file than the most-recently-modified one, so scan across recent files by
        // timestamp (throttled — it changes slowly).
        updateCodexQuota()

        // A subagent's rollout is not a session anyone is talking to. Its
        // tokens are counted above; it is not what the card shows, and not
        // one of the "other sessions" either — it used to take the card over
        // from its parent every time one was spawned.
        let now = Date()
        let candidates = liveCandidates(scan, now: now) { !self.isCodexSubagent($0) }
        let pick = pickSession(
            among: candidates, tracker: &codexSessions, now: now
        ) { path in
            var reading = self.codexActivity(path: path)
            reading.step = self.codexPlan(path: path)
            return reading
        }

        // Re-projected on every tick (not just when the cache changes) so the
        // 0%-and-counting-down display stays accurate as time passes between
        // Codex runs, not just at the moment the last reading was cached.
        return usage(
            from: pick, tokens: codexTokens, countingCached: countingCached,
            quotaWindows: codexQuotaCache.map { $0.rolledForward() })
    }

    /// Codex names a rollout's origin in its first line: "cli", "vscode", or
    /// `{"subagent": …}` for one it started itself.
    private func isCodexSubagent(_ path: String) -> Bool {
        if let known = codexSubagent[path] { return known }
        let head = tailLines(path: path, maxBytes: 0, headBytes: 16 * 1024).first ?? ""
        let answer = head.contains("\"source\":{\"subagent\"")
        codexSubagent[path] = answer
        return answer
    }

    /// Active `update_plan` → (currentStep, totalSteps, stepText), or nil.
    /// A plan only counts as CURRENT if it's newer than the last `task_complete`:
    /// once the planned task finished and a new turn began without its own plan, the
    /// stale plan must not linger on screen. Scanning newest-first, whichever comes
    /// first — a plan update or a task completion — decides.
    private func codexPlan(path: String) -> (current: Int, total: Int, text: String)? {
        for line in tailLines(path: path, maxBytes: 512 * 1024).reversed() {
            let maybePlan = line.contains("update_plan")
            let maybeDone = line.contains("\"task_complete\"")
            guard maybePlan || maybeDone,
                  let obj = parseJSON(line),
                  let payload = obj["payload"] as? [String: Any]
            else { continue }

            // Newest turn already ended → no active plan
            if payload["type"] as? String == "task_complete" { return nil }

            // Two plan encodings across Codex versions:
            //  · custom_tool_call → `input`: JS source `tools.update_plan({plan:[…]})`
            //  · function_call    → `arguments`: JSON `{"plan":[…]}` (name == update_plan)
            if let input = payload["input"] as? String, input.contains("update_plan") {
                return parseCodexPlan(input)
            }
            if payload["name"] as? String == "update_plan",
               let args = payload["arguments"] as? String {
                return parseCodexPlan(args)
            }
        }
        return nil
    }

    private func parseCodexPlan(_ input: String) -> (Int, Int, String)? {
        // Ordered [(step, status)] from the plan array. Key quoting is inconsistent
        // across Codex versions — `step:"…"` unquoted, `"status":"…"` quoted, or
        // vice-versa — so match each `{step, status}` pair with tolerant quoting.
        let pattern = "\"?step\"?\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"\\s*,\\s*"
            + "\"?status\"?\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\""
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = input as NSString
        let matches = re.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return nil }

        let steps: [(text: String, status: String)] = matches.map {
            (unescapeJS(ns.substring(with: $0.range(at: 1))),
             ns.substring(with: $0.range(at: 2)))
        }
        let total = steps.count
        // Current = the in_progress step; else the first not-yet-done step; else all done
        if let i = steps.firstIndex(where: { $0.status == "in_progress" }) {
            return (i + 1, total, clean(steps[i].text))
        }
        if let i = steps.firstIndex(where: { $0.status != "completed" }) {
            return (i + 1, total, clean(steps[i].text))
        }
        return (total, total, clean(steps.last?.text ?? ""))
    }

    private func unescapeJS(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\t", with: " ")
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    /// Refresh the cached quota from the NEWEST full rate-limit reading across recent
    /// session files (by timestamp). Codex emits the populated `rate_limits` block only
    /// occasionally and the freshest one can be in a different file than the active
    /// session, so a single-file tail scan is unreliable. Throttled since it changes
    /// slowly; lines without a populated block don't contain "used_percent" and are
    /// rejected cheaply, so the reversed scan stops at each file's newest reading fast.
    private func updateCodexQuota() {
        // Throttled whether or not the last scan found anything: a tree that
        // holds only side-pool readings would otherwise be re-walked on every
        // refresh.
        if let last = codexQuotaLastScan, Date().timeIntervalSince(last) < 60 { return }
        codexQuotaLastScan = Date()

        // Rollouts are filed under the day their session STARTED, and a
        // session can stay active for a week or more — the reading that
        // mattered in the field sat in a rollout begun seven days earlier,
        // outside the four directories this used to visit, so a subagent's
        // side-pool reading from today's directory won instead. The
        // directory window is therefore wide and the real filter is each
        // file's modification time; a listing of an absent day costs nothing.
        //
        // The cap is far above the token scan's: files are visited newest
        // first and the walk stops at the first one too old to hold a newer
        // reading than the best account reading so far, so in practice only
        // a handful are opened. The cap only bites if more than that many
        // files changed within the cut-off after the last account reading.
        let root = home + "/.codex/sessions"
        let cutoff = Date().addingTimeInterval(-3 * 86400)
        let scan = scanSessions(
            dirs: codexSessionDirs(root: root, daysBack: 45),
            todayStart: cutoff, limit: Self.maxQuotaScanFiles)
        let current = Set(scan.files.map(\.path))
        var rejected = codexQuotaRejected.filter { current.contains($0.key) }
        var budget = Self.maxQuotaScanBytes
        for entry in scan.files {
            // Newest first, so nothing after this file can be newer either.
            // A little slack covers a line flushed a moment after its event.
            if entry.mtime < codexQuotaDate.addingTimeInterval(-5) { break }
            if let seen = rejected[entry.path],
               seen.mtime == entry.mtime, seen.size == entry.size {
                continue
            }
            // Without an account reading to stop at, the budget is what
            // bounds a tree of large side-pool-only rollouts; whatever is
            // left over is picked up by the next scan, cheaply, because the
            // files inspected this time are remembered above.
            guard budget > 0 else { break }
            let window = min(Self.maxQuotaFileBytes, budget)
            budget -= min(Int(clamping: entry.size), window)
            // The newest USABLE account-pool line, not merely the newest
            // line: one rollout can carry a side-pool reading, or an account
            // reading with no displayable window, after a usable one.
            guard let line = newestMatchingLine(
                path: entry.path,
                maxBytes: window,
                containing: "used_percent",
                accepting: { self.codexAccountReading(in: $0) != nil }),
                let reading = codexAccountReading(in: line)
            else {
                rejected[entry.path] = (entry.mtime, entry.size)
                continue
            }
            if reading.ts > codexQuotaTS {
                codexQuotaTS = reading.ts
                codexQuotaDate = Self.parseTimestamp(reading.ts) ?? entry.mtime
                codexQuotaCache = reading.windows
            }
        }
        codexQuotaRejected = rejected
    }

    /// The timestamp and displayable windows of a rollout line, provided it
    /// is a reading of the account pool with at least one window left after
    /// the plan rules (see `QuotaWindow.codexWindows(from:)`).
    private func codexAccountReading(in line: String)
        -> (ts: String, windows: [QuotaWindow])?
    {
        guard let obj = parseJSON(line),
              let ts = obj["timestamp"] as? String,
              let payload = obj["payload"] as? [String: Any],
              let limits = payload["rate_limits"] as? [String: Any]
        else { return nil }
        let windows = QuotaWindow.codexWindows(from: limits)
        return windows.isEmpty ? nil : (ts, windows)
    }

    /// Rollout timestamps are ISO 8601 in UTC, with fractional seconds since
    /// some Codex version and without before it.
    private static func parseTimestamp(_ ts: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: ts) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: ts)
    }

    /// `<root>/YYYY/MM/DD` for today and the `daysBack - 1` days before it.
    /// Codex files each rollout under the day its session started.
    private func codexSessionDirs(root: String, daysBack: Int) -> [String] {
        let df = DateFormatter()
        df.dateFormat = "yyyy/MM/dd"
        return (0..<daysBack).compactMap { back in
            Calendar.current.date(byAdding: .day, value: -back, to: Date())
                .map { root + "/" + df.string(from: $0) }
        }
    }

    /// Sum per-request deltas (`last_token_usage`), NOT `total_token_usage`:
    /// forked/subagent sessions inherit the parent's cumulative totals, which
    /// would massively overcount today.
    private func accumulateCodexLine(_ line: String) {
        guard let obj = parseJSON(line),
              let ts = obj["timestamp"] as? String, ts >= todayStartISO,
              let payload = obj["payload"] as? [String: Any],
              payload["type"] as? String == "token_count",
              let info = payload["info"] as? [String: Any],
              let last = info["last_token_usage"] as? [String: Any]
        else { return }
        codexTokens += AgentTokenSplit.codex(last)
    }

    /// The phase is decided by the last significant event: task_complete
    /// (done) or an approval request is the user's turn; a call with no
    /// output yet is a tool running; anything else mid-turn is Codex writing
    /// its next step; turn_aborted is a turn the user stopped.
    private func codexActivity(path: String) -> SessionReading {
        // cwd lives in the head session_meta line, but that line embeds the full
        // system prompt (tens of KB) so a JSON parse would need the whole line.
        // cwd appears before the prompt, so pull it by substring from a head chunk.
        var project: String?
        if let head = tailLines(path: path, maxBytes: 0, headBytes: 16 * 1024).first,
           let cwd = extractJSONString(head, key: "cwd") {
            project = (cwd as NSString).lastPathComponent
        }

        // Working signals (Codex is mid-turn) vs waiting signals (turn ended /
        // needs the user). Newest-first, the first of either decides — so an active
        // command after a prior task_complete correctly reads as "working", not "wait".
        // token_count is ignored for state: it fires after every response, including
        // the final one, and would mask the real last event.
        let callTypes: Set<String> = [
            "custom_tool_call", "function_call", "local_shell_call",
        ]
        let workingTypes: Set<String> = [
            "custom_tool_call_output", "function_call_output",
            "local_shell_call_output", "agent_reasoning", "reasoning",
            "task_started", "user_message",
        ]
        // Activity = the last thing Codex SAID (agent_message / task_complete text),
        // never the shell commands it ran. If no message exists in the window (a long
        // command-only stretch), fall back to the latest reasoning title.
        var message: String?
        var reasoning: String?
        var phase = TurnPhase.stopped
        var stateDetermined = false
        for line in tailLines(path: path, maxBytes: 256 * 1024).reversed() {
            guard let obj = parseJSON(line),
                  let payload = obj["payload"] as? [String: Any],
                  let type = payload["type"] as? String
            else { continue }

            if !stateDetermined {
                if type == "task_complete" || type.contains("approval_request") {
                    phase = .awaitingUser; stateDetermined = true
                } else if type == "turn_aborted" {
                    // Esc. Not a working signal and not a request: without
                    // this the scan walked past it to the call that had been
                    // cut off and reported that as still running.
                    phase = .stopped; stateDetermined = true
                } else if callTypes.contains(type) {
                    phase = .toolRunning; stateDetermined = true
                } else if workingTypes.contains(type)
                            || (type == "message" && payload["role"] as? String == "user") {
                    phase = .generating; stateDetermined = true
                }
            }

            if message == nil {
                switch type {
                case "agent_message":
                    // Keep newlines/markdown so the renderer can lay out tables & lists
                    message = cleanMultiline(payload["message"] as? String ?? "")
                case "task_complete":
                    message = cleanMultiline(payload["last_agent_message"] as? String ?? "")
                default:
                    break
                }
                if message?.isEmpty == true { message = nil }
            }
            if reasoning == nil, type == "agent_reasoning" {
                let t = (payload["text"] as? String ?? "")
                    .replacingOccurrences(of: "**", with: "")
                let c = clean(t)
                if !c.isEmpty { reasoning = c }
            }

            if message != nil && stateDetermined { break }
        }
        return SessionReading(
            project: project, activity: message ?? reasoning, phase: phase)
    }

    /// Pull a JSON string value by key via substring scan — cheaper than parsing,
    /// and works on a truncated head chunk or embedded JS source.
    private func extractJSONString(_ s: String, key: String) -> String? {
        guard let r = s.range(of: "\"\(key)\":\"") else { return nil }
        let out = readJSString(s, from: r.upperBound)
        return out.isEmpty ? nil : out
    }

    /// Read a double-quoted string value starting just after the opening quote.
    /// Resolves \" \\ \n \t and stops at the closing unescaped quote.
    private func readJSString(_ s: String, from start: String.Index) -> String {
        var out = ""
        var i = start
        var escaped = false
        while i < s.endIndex {
            let c = s[i]
            if escaped {
                switch c {
                case "n", "t": out.append(" ")
                default: out.append(c)
                }
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else if c == "\"" {
                break
            } else {
                out.append(c)
            }
            i = s.index(after: i)
        }
        return out
    }

    // MARK: - File Helpers

    /// Feed complete NEW lines (since the stored offset) matching `prefilter`
    /// to `handler`, then advance the offset past the last complete line.
    private func consumeNewLines(path: String, size: UInt64,
                                 offsets: inout [String: UInt64],
                                 prefilter: String,
                                 handler: (String) -> Void) {
        var offset = offsets[path] ?? 0
        if size < offset { offset = 0 }  // truncated/rotated — dedupe absorbs re-reads
        guard size > offset, let fh = FileHandle(forReadingAtPath: path) else { return }
        defer { try? fh.close() }
        try? fh.seek(toOffset: offset)

        let chunkSize = 512 * 1024
        var buffer = Data()
        var consumedOffset = offset
        // One pool per block: a day's transcripts can run to hundreds of
        // megabytes, and the blocks `read` hands back are autoreleased.
        var more = true
        while more {
            more = autoreleasepool {
                guard let chunk = try? fh.read(upToCount: chunkSize),
                      !chunk.isEmpty
                else { return false }
                buffer.append(chunk)
                var consumedInBuffer = 0
                while let newline = buffer[consumedInBuffer...]
                    .firstIndex(of: UInt8(ascii: "\n"))
                {
                    let bytes = buffer[consumedInBuffer..<newline]
                    if let line = String(data: Data(bytes), encoding: .utf8),
                       line.contains(prefilter)
                    {
                        handler(line)
                    }
                    consumedInBuffer = newline + 1
                }
                if consumedInBuffer > 0 {
                    buffer.removeSubrange(0..<consumedInBuffer)
                    consumedOffset += UInt64(consumedInBuffer)
                }
                return true
            }
        }
        // Preserve an incomplete final line for the writer to finish.
        offsets[path] = consumedOffset
    }

    /// Read complete lines from the tail (or head, if headBytes > 0) of a file.
    private func tailLines(path: String, maxBytes: Int, headBytes: Int = 0) -> [String] {
        guard let fh = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? fh.close() }

        let data: Data
        if headBytes > 0 {
            data = (try? fh.read(upToCount: headBytes)) ?? Data()
        } else {
            let size = (try? fh.seekToEnd()) ?? 0
            let start = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
            try? fh.seek(toOffset: start)
            data = (try? fh.readToEnd()) ?? Data()
        }
        if headBytes > 0 {
            // A head read stops at a byte count, which may fall inside a
            // character. Decoded strictly that turned the whole line — the
            // one with the session's directory in it — into nothing.
            return data.split(separator: UInt8(ascii: "\n")).map {
                String(decoding: $0, as: UTF8.self)
            }
        }
        return data.split(separator: UInt8(ascii: "\n")).compactMap {
            String(data: Data($0), encoding: .utf8)
        }
    }

    /// Return the newest complete line containing `needle` that `accepting`
    /// also approves, scanning backwards with bounded memory. The total search
    /// window may be large, but each read is only 256 KB plus at most one
    /// partial line. The predicate runs only on lines that contain the needle,
    /// so it may afford to parse them.
    private func newestMatchingLine(
        path: String,
        maxBytes: Int,
        containing needle: String,
        accepting: (String) -> Bool = { _ in true }
    ) -> String? {
        guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        let lowerBound = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
        var cursor = size
        var suffix = Data()
        let chunkSize: UInt64 = 256 * 1024

        while cursor > lowerBound {
            let candidateStart = cursor > chunkSize ? cursor - chunkSize : 0
            let start = max(lowerBound, candidateStart)
            try? fh.seek(toOffset: start)
            guard let chunk = try? fh.read(upToCount: Int(cursor - start)),
                  !chunk.isEmpty
            else { break }

            var combined = chunk
            combined.append(suffix)
            let parts = combined.split(
                separator: UInt8(ascii: "\n"),
                omittingEmptySubsequences: false)
            let firstCompleteIndex = start == 0 ? 0 : 1
            if parts.count > firstCompleteIndex {
                for index in stride(
                    from: parts.count - 1,
                    through: firstCompleteIndex,
                    by: -1)
                {
                    guard !parts[index].isEmpty,
                          let line = String(data: Data(parts[index]), encoding: .utf8),
                          line.contains(needle), accepting(line)
                    else { continue }
                    return line
                }
            }
            suffix = parts.first.map { Data($0) } ?? Data()
            cursor = start
        }
        return nil
    }

    private func parseJSON(_ s: String) -> [String: Any]? {
        guard let d = s.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// Single line, capped length — display truncation happens at render time
    private func clean(_ s: String) -> String {
        let oneLine = s.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return oneLine.count > 120 ? String(oneLine.prefix(120)) + "…" : oneLine
    }

    /// Multi-line preserving — keeps newlines/markdown structure (tables, lists)
    /// for the renderer to lay out. Caps length so a huge message can't dominate.
    private func cleanMultiline(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 800 ? String(trimmed.prefix(800)) + "…" : trimmed
    }
}
