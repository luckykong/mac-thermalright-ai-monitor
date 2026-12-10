import Foundation
import Testing
@testable import MacTR

/// End-to-end over fake `~/.claude/projects` and `~/.codex/sessions` trees:
/// what state the collector reads off the end of a transcript, and which
/// session it puts on the card when there are several.
@Suite("Agent sessions: state and which one is shown")
struct AgentSessionTests {

    // MARK: Fixtures

    private static func makeHome() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("mactr-sessions-\(UUID().uuidString)")
    }

    /// The collector with no quota fetcher: the real one reads the keychain
    /// and asks Anthropic.
    private static func collector(_ home: URL) -> AgentUsageCollector {
        AgentUsageCollector(home: home.path, claudeQuota: nil)
    }

    private static func write(
        _ lines: [String], to url: URL, quietFor seconds: TimeInterval
    ) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n")
            .write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-seconds)],
            ofItemAtPath: url.path)
    }

    // Claude Code transcript lines, as it writes them: no spaces after the
    // colons, which the collector's substring prefilters rely on.

    private static func prompt(_ text: String, project: String) -> String {
        #"{"type":"user","cwd":"/work/\#(project)","message":{"role":"user","content":"\#(text)"}}"#
    }

    private static func said(_ text: String, project: String) -> String {
        #"{"type":"assistant","cwd":"/work/\#(project)","message":{"role":"assistant","content":[{"type":"text","text":"\#(text)"}]}}"#
    }

    private static func toolCall(project: String) -> String {
        #"{"type":"assistant","cwd":"/work/\#(project)","message":{"role":"assistant","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"swift build"}}]}}"#
    }

    private static let toolResult =
        #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}"#

    private static let interruption =
        #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]}}"#

    private static func claudeSession(_ home: URL, project: String) -> URL {
        home.appendingPathComponent(".claude/projects/-work-\(project)/\(project).jsonl")
    }

    // Codex rollout lines.

    private static func codexHead(project: String, subagent: Bool = false) -> String {
        let source = subagent ? #"{"subagent":{"other":"guardian"}}"# : #""cli""#
        return #"{"type":"session_meta","payload":{"id":"x","cwd":"/work/\#(project)","originator":"codex-tui","source":\#(source),"base_instructions":"…"}}"#
    }

    private static func codexEvent(_ type: String, _ extra: String = "") -> String {
        #"{"type":"event_msg","payload":{"type":"\#(type)"\#(extra)}}"#
    }

    private static func codexItem(_ type: String, _ extra: String = "") -> String {
        #"{"type":"response_item","payload":{"type":"\#(type)"\#(extra)}}"#
    }

    private static func codexSession(_ home: URL, name: String) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"
        return home.appendingPathComponent(
            ".codex/sessions/\(formatter.string(from: Date()))/rollout-\(name).jsonl")
    }

    // MARK: How long a phase is believed

    /// The card used to give up on any turn after 90 seconds of silence —
    /// and a transcript is silent for as long as a command runs.
    @Test("A call that is out is believed for half an hour, a pause between steps for five minutes")
    func phaseLimits() {
        #expect(TurnPhase.toolRunning.isWorking(quietFor: 5 * 60))
        #expect(TurnPhase.toolRunning.isWorking(quietFor: 29 * 60))
        #expect(!TurnPhase.toolRunning.isWorking(quietFor: 30 * 60))

        #expect(TurnPhase.generating.isWorking(quietFor: 4 * 60))
        #expect(!TurnPhase.generating.isWorking(quietFor: 5 * 60))

        #expect(!TurnPhase.awaitingUser.isWorking(quietFor: 0))
        #expect(TurnPhase.awaitingUser.isWaiting(quietFor: 14 * 60))
        #expect(!TurnPhase.awaitingUser.isWaiting(quietFor: 15 * 60))

        #expect(!TurnPhase.stopped.isWorking(quietFor: 0))
        #expect(!TurnPhase.stopped.isWaiting(quietFor: 0))
        for phase in [TurnPhase.toolRunning, .generating] {
            #expect(!phase.isWaiting(quietFor: 0))
        }
    }

    // MARK: Claude

    @Test("A build that has run for four minutes is still Claude working")
    func claudeLongTool() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.prompt("build it", project: "alpha"),
             Self.said("Building now.", project: "alpha"),
             Self.toolCall(project: "alpha")],
            to: Self.claudeSession(home, project: "alpha"), quietFor: 240)

        let claude = Self.collector(home).collect().claude
        #expect(claude.isWorking)
        #expect(!claude.isWaiting)
        #expect(claude.project == "alpha")
        #expect(claude.activity == "Building now.")
        #expect((claude.secondsSinceActive ?? 0) >= 240)
        #expect(!claude.isDormant)
    }

    @Test("Between steps Claude is working for five minutes, not for ten")
    func claudeBetweenSteps() throws {
        for (quiet, working) in [(120.0, true), (600.0, false)] {
            let home = Self.makeHome()
            defer { try? FileManager.default.removeItem(at: home) }
            try Self.write(
                [Self.prompt("go", project: "alpha"),
                 Self.toolCall(project: "alpha"),
                 Self.toolResult],
                to: Self.claudeSession(home, project: "alpha"), quietFor: quiet)
            #expect(Self.collector(home).collect().claude.isWorking == working)
        }
    }

    /// Esc leaves a user line and nothing after it. Read as a prompt, the
    /// card said "working" about a turn nobody was running.
    @Test("A turn stopped with Esc is neither working nor waiting")
    func claudeInterrupted() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.prompt("build it", project: "alpha"),
             Self.said("On it.", project: "alpha"),
             Self.toolCall(project: "alpha"),
             Self.interruption],
            to: Self.claudeSession(home, project: "alpha"), quietFor: 5)

        let claude = Self.collector(home).collect().claude
        #expect(!claude.isWorking)
        #expect(!claude.isWaiting)
        #expect(!claude.needsAttention)
        #expect(claude.activity == "On it.")
    }

    @Test("A reply with no answer is waiting, and flashes when first seen")
    func claudeWaiting() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.prompt("go", project: "alpha"),
             Self.said("All done.", project: "alpha")],
            to: Self.claudeSession(home, project: "alpha"), quietFor: 20)

        let claude = Self.collector(home).collect().claude
        #expect(claude.isWaiting)
        #expect(claude.needsAttention)
        #expect(!claude.isWorking)
    }

    /// The card used to show whichever file was written last, so a session
    /// that had finished and wanted an answer sat hidden behind one that
    /// was still writing.
    @Test("With several sessions the card shows the one waiting, and counts the rest")
    func claudeWaitingOutranksWorking() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.prompt("go", project: "alpha"),
             Self.said("Alpha is finished.", project: "alpha")],
            to: Self.claudeSession(home, project: "alpha"), quietFor: 200)
        // Newer, and mid-turn.
        try Self.write(
            [Self.prompt("go", project: "beta"),
             Self.said("Working on beta.", project: "beta"),
             Self.toolCall(project: "beta")],
            to: Self.claudeSession(home, project: "beta"), quietFor: 3)
        // Newer still, but stopped: not counted.
        try Self.write(
            [Self.prompt("go", project: "gamma"), Self.interruption],
            to: Self.claudeSession(home, project: "gamma"), quietFor: 1)

        let claude = Self.collector(home).collect().claude
        #expect(claude.project == "alpha")
        #expect(claude.activity == "Alpha is finished.")
        #expect(claude.isWaiting)
        #expect(!claude.isWorking)
        #expect(claude.otherSessions == 1)
        #expect(claude.otherSessionsWaiting == 0)
    }

    @Test("Of two working sessions the newer is shown and the other counted")
    func claudeNewestWorking() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        for (project, quiet) in [("alpha", 40.0), ("beta", 2.0)] {
            try Self.write(
                [Self.prompt("go", project: project),
                 Self.said("Working on \(project).", project: project),
                 Self.toolCall(project: project)],
                to: Self.claudeSession(home, project: project), quietFor: quiet)
        }
        let claude = Self.collector(home).collect().claude
        #expect(claude.project == "beta")
        #expect(claude.isWorking)
        #expect(claude.otherSessions == 1)
    }

    @Test("Two sessions waiting: the newer is shown and the other said to be waiting")
    func claudeTwoWaiting() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        for (project, quiet) in [("alpha", 300.0), ("beta", 30.0)] {
            try Self.write(
                [Self.prompt("go", project: project),
                 Self.said("Done with \(project).", project: project)],
                to: Self.claudeSession(home, project: project), quietFor: quiet)
        }
        let claude = Self.collector(home).collect().claude
        #expect(claude.project == "beta")
        #expect(claude.otherSessions == 1)
        #expect(claude.otherSessionsWaiting == 1)
    }

    /// A session nobody has touched for hours is shown — the card is not
    /// blank — but it is neither working nor waiting, and with the other
    /// agent the same the panel may go over to its clock layout.
    @Test("An old session is shown as idle, and dormant after half an hour")
    func claudeDormant() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.prompt("go", project: "alpha"),
             Self.said("All done.", project: "alpha")],
            to: Self.claudeSession(home, project: "alpha"), quietFor: 2 * 3600)

        let agents = Self.collector(home).collect()
        #expect(agents.claude.project == "alpha")
        #expect(!agents.claude.isWaiting && !agents.claude.isWorking)
        #expect(agents.claude.isDormant)
        // No ~/.codex at all: not found, which is dormant too.
        #expect(!agents.codex.available)
        #expect(agents.isDormant)
    }

    // MARK: Codex

    @Test("A Codex command that has run for four minutes is still Codex working")
    func codexLongTool() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.codexHead(project: "beta"),
             Self.codexEvent("task_started"),
             Self.codexEvent("agent_message", #","message":"Running the tests.""#),
             Self.codexItem("custom_tool_call", #","name":"exec","input":"swift test""#)],
            to: Self.codexSession(home, name: "main"), quietFor: 240)

        let codex = Self.collector(home).collect().codex
        #expect(codex.isWorking)
        #expect(codex.project == "beta")
        #expect(codex.activity == "Running the tests.")
    }

    /// The scan used to walk past `turn_aborted` to the call it had cut
    /// off, and report that as still running.
    @Test("A Codex turn stopped with Esc is neither working nor waiting")
    func codexAborted() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.codexHead(project: "beta"),
             Self.codexEvent("task_started"),
             Self.codexItem("custom_tool_call", #","name":"exec","input":"sleep 600""#),
             Self.codexEvent("turn_aborted", #","reason":"interrupted""#)],
            to: Self.codexSession(home, name: "main"), quietFor: 4)

        let codex = Self.collector(home).collect().codex
        #expect(!codex.isWorking)
        #expect(!codex.isWaiting)
    }

    @Test("A finished Codex turn is waiting")
    func codexWaiting() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.codexHead(project: "beta"),
             Self.codexEvent("task_started"),
             Self.codexEvent("task_complete", #","last_agent_message":"All four pushed.""#)],
            to: Self.codexSession(home, name: "main"), quietFor: 30)

        let codex = Self.collector(home).collect().codex
        #expect(codex.isWaiting)
        #expect(codex.activity == "All four pushed.")
    }

    /// Codex starts a "guardian" subagent of its own, in a rollout of its
    /// own, newer than the session that started it. That rollout used to
    /// take the card over.
    @Test("A subagent's rollout is neither shown nor counted")
    func codexSubagentIsNotASession() throws {
        let home = Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(
            [Self.codexHead(project: "beta"),
             Self.codexEvent("task_started"),
             Self.codexEvent("agent_message", #","message":"Asking for a review.""#),
             Self.codexItem("function_call", #","name":"spawn","arguments":"{}""#)],
            to: Self.codexSession(home, name: "main"), quietFor: 20)
        try Self.write(
            [Self.codexHead(project: "guardian", subagent: true),
             Self.codexEvent("task_started"),
             Self.codexEvent("agent_message", #","message":"Reviewing.""#),
             Self.codexItem("reasoning")],
            to: Self.codexSession(home, name: "guardian"), quietFor: 1)

        let codex = Self.collector(home).collect().codex
        #expect(codex.project == "beta")
        #expect(codex.activity == "Asking for a review.")
        #expect(codex.isWorking)
        #expect(codex.otherSessions == 0)
    }
}

/// The quota is asked for over the network, at most every five minutes, and
/// the endpoint rate-limits. The answer used to live in memory only, so
/// every launch asked again.
@Suite("Claude quota: kept across launches")
struct ClaudeUsageCacheTests {

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() { lock.lock(); value += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    }

    /// A value that can be changed under a fetcher's feet: who is signed
    /// in, or what time it is.
    private final class Box<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) { stored = value }
        var value: Value {
            get { lock.lock(); defer { lock.unlock() }; return stored }
            set { lock.lock(); stored = newValue; lock.unlock() }
        }
    }

    /// The account the tests that are not about accounts run as. Always
    /// given: left to its default the fetcher would read the real
    /// `~/.claude.json` of whoever runs the tests.
    private static let someone = "someone"

    private static func cacheURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("mactr-usage-\(UUID().uuidString)")
            .appendingPathComponent("claude-usage.json")
    }

    private static func window(_ used: Double) -> QuotaWindow {
        QuotaWindow(
            label: "5h", usedPercent: used,
            resetsAt: Date().addingTimeInterval(3 * 3600))
    }

    @Test("A second launch shows the last answer and does not ask again")
    func answerSurvivesRelaunch() {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let asked = Counter()
        let first = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) {
            asked.increment()
            return .windows([Self.window(30)])
        }
        #expect(first.windows(waitingForRefresh: true).map(\.usedPercent) == [30])
        #expect(asked.count == 1)
        // Inside the five minutes, the same process does not ask twice either.
        #expect(first.windows(waitingForRefresh: true).map(\.usedPercent) == [30])
        #expect(asked.count == 1)

        let askedAgain = Counter()
        let second = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) {
            askedAgain.increment()
            return .unavailable("HTTP 429")
        }
        #expect(second.windows(waitingForRefresh: true).map(\.usedPercent) == [30])
        #expect(askedAgain.count == 0)
    }

    /// Fifteen minutes after a refusal, whoever is running then. Restarting
    /// the app used to be a way to ask again at once — and be refused again.
    @Test("A refusal is waited out across launches too")
    func backOffSurvivesRelaunch() {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let asked = Counter()
        let refused = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) {
            asked.increment()
            return .unavailable("HTTP 429")
        }
        #expect(refused.windows(waitingForRefresh: true).isEmpty)
        #expect(asked.count == 1)

        let askedAgain = Counter()
        let next = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) {
            askedAgain.increment()
            return .windows([Self.window(10)])
        }
        #expect(next.windows(waitingForRefresh: true).isEmpty)
        #expect(askedAgain.count == 0)
    }

    @Test("A refusal does not discard the reading before it")
    func refusalKeepsTheLastReading() throws {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        // A reading ten minutes old whose next attempt is due.
        try Self.store(
            at: url, fetchedAgo: 600, nextAttemptIn: -60, used: 42)
        let asked = Counter()
        let fetcher = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) {
            asked.increment()
            return .unavailable("HTTP 429")
        }
        #expect(fetcher.windows(waitingForRefresh: true).map(\.usedPercent) == [42])
        #expect(asked.count == 1)
    }

    /// Passed off as current, a figure nothing has confirmed since the
    /// morning is worse than no figure.
    @Test("A reading older than six hours is not shown")
    func staleReadingIsDropped() throws {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        try Self.store(
            at: url, fetchedAgo: 7 * 3600, nextAttemptIn: -60, used: 42)
        let offline = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) { .unavailable("offline") }
        #expect(offline.windows(waitingForRefresh: true).isEmpty)

        // And a fresh answer replaces it.
        try Self.store(
            at: url, fetchedAgo: 7 * 3600, nextAttemptIn: -60, used: 42)
        let online = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) { .windows([Self.window(55)]) }
        #expect(online.windows(waitingForRefresh: true).map(\.usedPercent) == [55])
    }

    @Test("A cache that cannot be read is ignored, not fatal")
    func unreadableCacheIsIgnored() throws {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)

        let fetcher = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) { .windows([Self.window(12)]) }
        #expect(fetcher.windows(waitingForRefresh: true).map(\.usedPercent) == [12])
    }

    /// A stored wait is honoured, but never one longer than the class would
    /// have set: a clock that was wrong when the file was written must not
    /// keep the quota off the card for a year.
    @Test("A stored wait far in the future is cut to the usual one")
    func absurdWaitIsCapped() throws {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try Self.store(
            at: url, fetchedAgo: 60, nextAttemptIn: 365 * 86400, used: 42)

        let asked = Counter()
        let fetcher = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) {
            asked.increment()
            return .windows([Self.window(50)])
        }
        // Not due yet — but the file now on disk says when it will be.
        #expect(fetcher.windows(waitingForRefresh: true).map(\.usedPercent) == [42])
        #expect(asked.count == 0)
    }

    // MARK: Whose reading it is

    /// Sign out of one Claude account and in to another, restart inside the
    /// five minutes, and the card showed the first account's quota — for up
    /// to six hours if the second account's requests then failed.
    @Test("Another account's reading is not shown after a relaunch, nor its wait honoured")
    func relaunchAsAnotherAccount() {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let first = ClaudeUsageFetcher(cacheURL: url, account: { "alice" }) {
            .windows([Self.window(30)])
        }
        #expect(first.windows(waitingForRefresh: true).map(\.usedPercent) == [30])

        // Bob's first request fails. He is asked for at once all the same —
        // the five minutes were Alice's — and sees nothing of hers.
        let asked = Counter()
        let second = ClaudeUsageFetcher(cacheURL: url, account: { "bob" }) {
            asked.increment()
            return .unavailable("HTTP 401")
        }
        #expect(second.windows(waitingForRefresh: true).isEmpty)
        #expect(asked.count == 1)

        // Nor does Alice get her reading back from a file Bob has written.
        let third = ClaudeUsageFetcher(cacheURL: url, account: { "alice" }) {
            .windows([Self.window(31)])
        }
        #expect(third.windows(waitingForRefresh: true).map(\.usedPercent) == [31])
    }

    @Test("A reading saved before readings had an owner is not taken on trust")
    func unownedReadingIsNotShown() throws {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try Self.store(at: url, fetchedAgo: 60, nextAttemptIn: 240, used: 42, account: nil)

        let asked = Counter()
        let fetcher = ClaudeUsageFetcher(cacheURL: url, account: { Self.someone }) {
            asked.increment()
            return .unavailable("offline")
        }
        #expect(fetcher.windows(waitingForRefresh: true).isEmpty)
        #expect(asked.count == 1)

        // With nobody known to be signed in — before and now — there is no
        // one to tell apart, and the file is used as it always was.
        try Self.store(at: url, fetchedAgo: 60, nextAttemptIn: 240, used: 42, account: nil)
        let anonymous = ClaudeUsageFetcher(cacheURL: url, account: { nil }) {
            .unavailable("offline")
        }
        #expect(anonymous.windows(waitingForRefresh: true).map(\.usedPercent) == [42])
    }

    @Test("Changing account while running drops the reading at the next look, five minutes on at most")
    func accountChangesWhileRunning() {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let who = Box<String?>("alice")
        let now = Box(Date())
        let answer = Box(ClaudeUsageFetcher.Outcome.windows([Self.window(30)]))
        let asked = Counter()
        let fetcher = ClaudeUsageFetcher(
            cacheURL: url, clock: { now.value }, account: { who.value }
        ) {
            asked.increment()
            return answer.value
        }
        #expect(fetcher.windows(waitingForRefresh: true).map(\.usedPercent) == [30])

        // Bob signs in and his requests are refused.
        who.value = "bob"
        answer.value = .unavailable("HTTP 403")
        // Nobody has looked yet.
        now.value += 60
        #expect(fetcher.windows(waitingForRefresh: true).map(\.usedPercent) == [30])
        #expect(asked.count == 1)
        now.value += 241
        #expect(fetcher.windows(waitingForRefresh: true).isEmpty)
        #expect(asked.count == 2)

        // Bob is now waiting out his own refusal: fifteen minutes. Alice
        // comes back after six of them, is noticed, and is asked for at once.
        who.value = "alice"
        answer.value = .windows([Self.window(33)])
        now.value += 6 * 60
        #expect(fetcher.windows(waitingForRefresh: true).map(\.usedPercent) == [33])
        #expect(asked.count == 3)

        // Signing out leaves nobody for the reading to belong to.
        who.value = nil
        answer.value = .unavailable("no Claude Code credentials in the keychain")
        now.value += 301
        #expect(fetcher.windows(waitingForRefresh: true).isEmpty)
    }

    @Test("While the account stays the same, a look at it asks nothing of the endpoint")
    func lookingAtTheAccountIsNotAsking() {
        let url = Self.cacheURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let now = Box(Date())
        let asked = Counter()
        let fetcher = ClaudeUsageFetcher(
            cacheURL: url, clock: { now.value }, account: { Self.someone }
        ) {
            asked.increment()
            return .unavailable("HTTP 429")
        }
        #expect(fetcher.windows(waitingForRefresh: true).isEmpty)
        #expect(asked.count == 1)
        // Six and twelve minutes into a fifteen-minute wait: two looks at
        // who is signed in, no request.
        now.value += 6 * 60
        _ = fetcher.windows(waitingForRefresh: true)
        now.value += 6 * 60
        _ = fetcher.windows(waitingForRefresh: true)
        #expect(asked.count == 1)
        now.value += 4 * 60
        _ = fetcher.windows(waitingForRefresh: true)
        #expect(asked.count == 2)
    }

    @Test("The signed-in account is read from Claude Code's own record, as a digest")
    func signedInAccount() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("mactr-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent(".claude.json")
        func signedIn(_ json: String) throws -> String? {
            try Data(json.utf8).write(to: file)
            return ClaudeUsageFetcher.signedInAccount(home: home.path)
        }

        // Nobody has ever signed in here.
        #expect(ClaudeUsageFetcher.signedInAccount(home: home.path) == nil)

        let alice = try #require(try signedIn(
            #"{"numStartups":7,"oauthAccount":{"accountUuid":"1b9d6bcd-aaaa","organizationUuid":"org-1","emailAddress":"a@example.com"}}"#))
        // The same account is the same digest, and the digest is not the id.
        #expect(try signedIn(
            #"{"oauthAccount":{"organizationUuid":"org-1","accountUuid":"1b9d6bcd-aaaa"},"numStartups":8}"#) == alice)
        #expect(!alice.contains("1b9d6bcd"))
        #expect(alice.count == 32)
        // Another person, or the same person in another organisation, whose
        // quota is another quota.
        #expect(try signedIn(
            #"{"oauthAccount":{"accountUuid":"7c9e6679-bbbb","organizationUuid":"org-1"}}"#) != alice)
        #expect(try signedIn(
            #"{"oauthAccount":{"accountUuid":"1b9d6bcd-aaaa","organizationUuid":"org-2"}}"#) != alice)
        // Signed out, or not a file this can read.
        #expect(try signedIn(#"{"numStartups":9}"#) == nil)
        #expect(try signedIn("not json") == nil)
    }

    /// The file as `ClaudeUsageFetcher` writes it: `JSONEncoder`'s default
    /// dates, seconds since 2001.
    private static func store(
        at url: URL, fetchedAgo: TimeInterval, nextAttemptIn: TimeInterval, used: Double,
        account: String? = someone
    ) throws {
        let now = Date()
        func stamp(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate }
        let json = """
            {"fetchedAt":\(stamp(now.addingTimeInterval(-fetchedAgo))),\
            "nextAttempt":\(stamp(now.addingTimeInterval(nextAttemptIn))),\
            \(account.map { "\"account\":\"\($0)\"," } ?? "")\
            "windows":[{"label":"7d","usedPercent":\(used),\
            "resetsAt":\(stamp(now.addingTimeInterval(4 * 86400)))}]}
            """
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
    }
}
