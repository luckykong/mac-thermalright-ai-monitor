// ClaudeUsageFetcher.swift — Claude rate-limit windows from Anthropic's
// OAuth usage endpoint
//
// Codex records `rate_limits.primary`/`secondary` on every rollout line, so
// its quota falls out of transcripts MacTR already reads (see
// AgentUsageCollector.updateCodexQuota). Claude Code persists nothing
// comparable — not in ~/.claude/projects, not in stats-cache.json, nowhere on
// disk. Asking the API is the only way to get it.
//
// This is the one and only place MacTR touches the network.
//
// The last answer is kept on disk, along with when the endpoint may next be
// asked. Without that every launch asked again — the answer lived only in
// memory — and a handful of launches inside a few minutes drew a 429, after
// which the card had no quota on it for a quarter of an hour.
//
// What is kept belongs to an account. The file records whose it is, and a
// reading — and the wait that goes with it — is dropped the moment someone
// else is found to be signed in, at launch or while running.
//
// It NEVER refreshes the token. The refresh token in the
// "Claude Code-credentials" keychain item is shared with Claude Code itself,
// and rotating it signs Claude Code out. When the access token expires the
// quota simply disappears from the dashboard until Claude Code renews it in
// the course of normal use — which it does on its own.

import CryptoKit
import Foundation

final class ClaudeUsageFetcher: @unchecked Sendable {

    private static let endpoint = URL(
        string: "https://api.anthropic.com/api/oauth/usage")!
    private static let keychainService = "Claude Code-credentials"
    private static let betaHeader = "oauth-2025-04-20"

    /// Quota moves slowly, and the endpoint rate-limits, so this is deliberately
    /// far longer than the metrics tick that calls `windows()`.
    private static let refreshInterval: TimeInterval = 5 * 60
    /// After a failure, wait longer before trying again rather than hammering.
    private static let retryInterval: TimeInterval = 15 * 60
    private static let requestTimeout: TimeInterval = 10

    /// Windows to display, in order. The endpoint also reports per-model
    /// seven-day windows; the two headline ones are what fit on the card.
    private static let windowKeys: [(key: String, label: String)] = [
        ("five_hour", "5h"),
        ("seven_day", "7d"),
    ]

    /// A reading older than this is not shown: the number would be passed
    /// off as current when nothing has confirmed it for hours.
    static let maxReadingAge: TimeInterval = 6 * 3600

    /// What one attempt came back with: windows, or the reason there are none.
    enum Outcome: Sendable {
        case windows([QuotaWindow])
        case unavailable(String)
    }

    /// `~/Library/Caches/com.beret21.MacTR/claude-usage.json`. Spelled out
    /// rather than taken from the bundle identifier, so that the bare binary
    /// (`--snapshot`, `--benchmark`) shares it with the app.
    static var defaultCacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("com.beret21.MacTR", isDirectory: true)
            .appendingPathComponent("claude-usage.json")
    }

    private let queue = DispatchQueue(
        label: "com.beret21.MacTR.claude-usage", qos: .utility)
    private let lock = NSLock()
    private var cachedWindows: [QuotaWindow] = []
    private var fetchedAt: Date?
    private var nextAttempt = Date.distantPast
    /// Who was signed in at the last look. The reading, and the wait in
    /// `nextAttempt`, are that account's and nobody else's.
    private var lastAccount: String?
    /// When to look at who is signed in again. Never later than the next
    /// attempt would be after a success, so that a refusal's longer wait
    /// does not also put off noticing that the account has changed.
    private var nextAccountCheck = Date.distantPast
    private var refreshing = false
    private let cacheURL: URL?
    private let account: @Sendable () -> String?
    private let clock: @Sendable () -> Date
    private let source: @Sendable () -> Outcome

    /// Everything outside the class is injectable, so that a test can run it
    /// against a temporary file, a clock it moves by hand, a named account
    /// and a counted, canned answer. `source` is last, and `account` next to
    /// it, so that a trailing closure after `account:` is the source.
    init(
        cacheURL: URL? = ClaudeUsageFetcher.defaultCacheURL,
        clock: @escaping @Sendable () -> Date = { Date() },
        account: @escaping @Sendable () -> String? = { ClaudeUsageFetcher.signedInAccount() },
        source: @escaping @Sendable () -> Outcome = { ClaudeUsageFetcher.askAnthropic() }
    ) {
        self.cacheURL = cacheURL
        self.account = account
        self.clock = clock
        self.source = source
        loadCache()
    }
    /// nil once a fetch has succeeded, the failure reason otherwise. Starts as
    /// a sentinel so the first outcome — success or failure — always logs.
    private var loggedState: String? = "(not attempted)"

    /// Returns immediately with whatever was last fetched, kicking off a
    /// background refresh when due. Never blocks the metrics loop on I/O —
    /// unless `waitingForRefresh`, which is for tests.
    func windows(waitingForRefresh: Bool = false) -> [QuotaWindow] {
        let now = clock()
        lock.lock()
        let due = !refreshing && (now >= nextAttempt || now >= nextAccountCheck)
        if due { refreshing = true }
        lock.unlock()

        if due {
            if waitingForRefresh {
                queue.sync { refresh() }
            } else {
                queue.async { [weak self] in self?.refresh() }
            }
        }

        lock.lock()
        defer { lock.unlock() }
        guard let fetchedAt,
              clock().timeIntervalSince(fetchedAt) < Self.maxReadingAge
        else { return [] }
        return cachedWindows.filter { !$0.isExpired }
    }

    // MARK: - Refresh

    private func refresh() {
        // Who is signed in comes first. If it is no longer whoever the
        // reading was fetched for, the reading goes before anything else
        // happens — the attempt below may well fail, and a failure keeps
        // what is there.
        let signedIn = account()
        let now = clock()

        lock.lock()
        let changed = adoptLocked(signedIn)
        nextAccountCheck = now.addingTimeInterval(Self.refreshInterval)
        guard now >= nextAttempt else {
            // Only here to look at the account, and it is the same one.
            refreshing = false
            lock.unlock()
            return
        }
        lock.unlock()
        if changed {
            log("[Agents] Claude account changed; the last usage reading was not this one's")
        }

        let outcome = source()
        let finished = clock()

        lock.lock()
        refreshing = false
        switch outcome {
        case .windows(let windows):
            cachedWindows = windows
            fetchedAt = finished
            nextAttempt = finished.addingTimeInterval(Self.refreshInterval)
        case .unavailable:
            nextAttempt = finished.addingTimeInterval(Self.retryInterval)
        }
        let stored = Stored(
            fetchedAt: fetchedAt, nextAttempt: nextAttempt, account: lastAccount,
            windows: cachedWindows.map {
                Stored.Window(
                    label: $0.label, usedPercent: $0.usedPercent,
                    resetsAt: $0.resetsAt)
            })
        lock.unlock()
        saveCache(stored)

        switch outcome {
        case .windows(let windows):
            let summary = windows
                .map { "\($0.label) \(Int($0.usedPercent.rounded()))%" }
                .joined(separator: ", ")
            note(nil, detail: summary.isEmpty ? "no windows reported" : summary)
        case .unavailable(let reason):
            note(reason)
        }
    }

    /// Makes `signedIn` the account everything held is for. If that is a
    /// change, what was held was someone else's: the reading is dropped, and
    /// so is the wait — it was that account's refusal, or that account's
    /// five minutes. Returns whether a reading was dropped. Caller holds
    /// `lock`.
    private func adoptLocked(_ signedIn: String?) -> Bool {
        guard signedIn != lastAccount else { return false }
        let hadReading = fetchedAt != nil
        lastAccount = signedIn
        cachedWindows = []
        fetchedAt = nil
        nextAttempt = .distantPast
        return hadReading
    }

    /// A fingerprint of the Claude account Claude Code is signed in to, or
    /// nil when there is none to be read.
    ///
    /// Claude Code keeps who is signed in — account and organisation — in
    /// `~/.claude.json`, beside the token it keeps in the keychain. The
    /// access token would not do for this: it is replaced every few hours
    /// with the account unchanged. What is returned is a digest, so that the
    /// cache file is not one more place an account identifier lies in the
    /// clear.
    static func signedInAccount(home: String = NSHomeDirectory()) -> String? {
        // The file runs to hundreds of kilobytes and this is called from
        // whatever thread builds the fetcher.
        autoreleasepool {
            let url = URL(fileURLWithPath: home).appendingPathComponent(".claude.json")
            guard let data = try? Data(contentsOf: url),
                  let root = (try? JSONSerialization.jsonObject(with: data))
                      as? [String: Any],
                  let account = root["oauthAccount"] as? [String: Any],
                  let uuid = account["accountUuid"] as? String, !uuid.isEmpty
            else { return nil }
            let organization = account["organizationUuid"] as? String ?? ""
            return SHA256.hash(data: Data("\(uuid)/\(organization)".utf8))
                .prefix(16).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// The live source: Claude Code's token from the keychain, then the
    /// usage endpoint.
    static func askAnthropic() -> Outcome {
        guard let credentials = loadCredentials() else {
            return .unavailable("no Claude Code credentials in the keychain")
        }
        // Expired is normal, not an error: Claude Code renews it whenever it is
        // next used, and refreshing it here would sign Claude Code out.
        guard !credentials.isExpired else {
            return .unavailable(
                "Claude Code access token is expired; waiting for it to renew")
        }
        switch fetch(token: credentials.accessToken) {
        case .success(let payload):
            return .windows(parse(payload))
        case .failure(let failure):
            return .unavailable(failure.reason)
        }
    }

    // MARK: - Disk cache

    private struct Stored: Codable {
        struct Window: Codable {
            let label: String
            let usedPercent: Double
            let resetsAt: Date?
        }
        var fetchedAt: Date?
        var nextAttempt: Date
        /// `signedInAccount()` when this was written. Absent from files
        /// written before readings were tied to an account.
        var account: String?
        var windows: [Window]
    }

    private func loadCache() {
        lastAccount = account()
        guard let cacheURL,
              let data = try? Data(contentsOf: cacheURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }
        let now = clock()
        // A reading from the future is a clock that has been set back since;
        // nothing in the file can be trusted to be in order then.
        if let fetchedAt = stored.fetchedAt, fetchedAt > now.addingTimeInterval(60) {
            return
        }
        // Someone else's reading, and someone else's wait: start clean, as
        // if there were no file.
        guard stored.account == lastAccount else {
            if stored.fetchedAt != nil {
                log("[Agents] Claude usage from the last run is not known to be this account's; asking again")
            }
            return
        }
        cachedWindows = stored.windows.map {
            QuotaWindow(
                label: $0.label, usedPercent: $0.usedPercent, resetsAt: $0.resetsAt)
        }
        fetchedAt = stored.fetchedAt
        // Honour the wait the last run was under, but never a longer one
        // than this class would have set.
        nextAttempt = min(stored.nextAttempt, now.addingTimeInterval(Self.retryInterval))
        if fetchedAt != nil {
            let summary = cachedWindows
                .filter { !$0.isExpired }
                .map { "\($0.label) \(Int($0.usedPercent.rounded()))%" }
                .joined(separator: ", ")
            log("[Agents] Claude usage (from the last run): "
                + (summary.isEmpty ? "nothing current" : summary))
        }
    }

    private func saveCache(_ stored: Stored) {
        guard let cacheURL, let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
    }

    /// Logs only on a change of state, so a persistent problem does not repeat
    /// every refresh while a recovery still shows up.
    private func note(_ reason: String?, detail: String = "") {
        lock.lock()
        let changed = loggedState != reason
        loggedState = reason
        lock.unlock()
        guard changed else { return }
        if let reason {
            log("[Agents] Claude usage unavailable — \(reason)")
        } else {
            log("[Agents] Claude usage: \(detail)")
        }
    }

    // MARK: - Keychain

    private struct Credentials {
        let accessToken: String
        let expiresAt: Date?

        var isExpired: Bool {
            guard let expiresAt else { return false }
            return expiresAt <= Date()
        }
    }

    /// Reads the token through `/usr/bin/security` rather than
    /// `SecItemCopyMatching`. The keychain ACL is keyed to the requesting
    /// binary's signature, and MacTR is ad-hoc signed — every rebuild produces
    /// a new identity and would re-prompt. `security` is a stable system binary
    /// the user grants once.
    private static func loadCredentials() -> Credentials? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = [
            "find-generic-password", "-s", keychainService, "-w",
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }

        guard let root = (try? JSONSerialization.jsonObject(with: data))
                  as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String,
              !token.isEmpty
        else { return nil }

        // expiresAt is milliseconds since the epoch.
        let expiresAt = (oauth["expiresAt"] as? NSNumber)
            .map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return Credentials(accessToken: token, expiresAt: expiresAt)
    }

    // MARK: - Network

    /// Carries a short human-readable reason for the log; nothing here is
    /// actionable in code, every failure just means "no quota to show".
    private struct FetchFailure: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    /// The completion handler writes on URLSession's queue while `fetch` blocks
    /// on the semaphore. The signal/wait pair already orders the write before the
    /// read, but that ordering is invisible to the compiler, so the value travels
    /// through a lock it can see rather than a captured `var`.
    private final class FetchResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Result<[String: Any], FetchFailure> =
            .failure(FetchFailure("request never completed"))

        func set(_ newValue: Result<[String: Any], FetchFailure>) {
            lock.lock()
            defer { lock.unlock() }
            value = newValue
        }

        func get() -> Result<[String: Any], FetchFailure> {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    private static func fetch(token: String) -> Result<[String: Any], FetchFailure> {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = requestTimeout
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(betaHeader, forHTTPHeaderField: "anthropic-beta")

        let semaphore = DispatchSemaphore(value: 0)
        let result = FetchResultBox()

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                result.set(.failure(FetchFailure(error.localizedDescription)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                result.set(.failure(FetchFailure("no HTTP response")))
                return
            }
            guard http.statusCode == 200 else {
                // 401/403 usually means the token lacks the usage scope; 429 is
                // the endpoint asking us to back off. Both just mean "no data".
                result.set(.failure(FetchFailure("HTTP \(http.statusCode)")))
                return
            }
            guard let data,
                  let json = (try? JSONSerialization.jsonObject(with: data))
                      as? [String: Any]
            else {
                result.set(.failure(FetchFailure("unreadable response body")))
                return
            }
            result.set(.success(json))
        }
        task.resume()

        if semaphore.wait(timeout: .now() + requestTimeout + 5) == .timedOut {
            task.cancel()
            return .failure(FetchFailure("timed out"))
        }
        return result.get()
    }

    private static func parse(_ payload: [String: Any]) -> [QuotaWindow] {
        windowKeys.compactMap { key, label in
            guard let window = payload[key] as? [String: Any],
                  let used = (window["utilization"] as? NSNumber)?.doubleValue
            else { return nil }
            return QuotaWindow(
                label: label,
                usedPercent: used,
                resetsAt: date(from: window["resets_at"]))
        }
    }

    /// ISO 8601, with or without fractional seconds.
    private static func date(from value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }
}
