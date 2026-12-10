// AppState.swift — App-wide state management
//
// USB I/O runs entirely on a background queue. Only UI state updates
// dispatch to @MainActor. This prevents USB timeouts from blocking
// the main thread (which causes macOS rainbow spinner + keyboard freeze).

import AppKit
import Foundation
import Observation
import Synchronization

// MARK: - Display Set

extension Notification.Name {
    static let deviceStateChanged = Notification.Name("deviceStateChanged")
}

enum DisplaySet: String, CaseIterable, Identifiable, Sendable {
    case systemMonitor = "System Monitor"

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        switch self {
        case .systemMonitor: language.text(.systemMonitor)
        }
    }
}

enum DisplayPauseReason: String, Equatable, Sendable {
    case manual
    case schedule

    var internalStatusMessage: String {
        switch self {
        case .manual: "Paused"
        case .schedule: "Paused by daily schedule"
        }
    }

    func statusMessage(language: AppLanguage) -> String {
        switch self {
        case .manual: language.text(.paused)
        case .schedule: language.text(.pausedBySchedule)
        }
    }
}

enum AppRuntimeState: Equatable, Sendable {
    case stopped
    case connecting
    case running
    case paused(DisplayPauseReason)
    case disconnected
    case error(String)
}

// MARK: - AppState

@Observable
@MainActor
final class AppState {

    let preferences: AppPreferences

    // Connection (UI-facing)
    private(set) var isConnected = false
    private(set) var deviceInfo: DeviceInfo?
    private(set) var statusMessage = "Stopped"
    private(set) var runtimeState: AppRuntimeState = .stopped
    private(set) var pauseReason: DisplayPauseReason?

    // Metrics (for menu bar display)
    private(set) var frameCount = 0
    private(set) var lastFrameSize = 0
    private(set) var customScriptSnapshot = CustomScriptSnapshot.disabled

    // MARK: - Internal

    private var engine: DisplayEngine?
    private var engineGeneration: UUID?

    init(preferences: AppPreferences = AppPreferences()) {
        self.preferences = preferences
    }

    var isPaused: Bool { pauseReason != nil }

    var localizedStatusMessage: String {
        AppLocalization.localizedStatus(statusMessage, language: preferences.language)
    }

    // MARK: - Lifecycle

    func start() {
        guard engine == nil, pauseReason == nil else { return }
        let generation = UUID()
        engineGeneration = generation
        runtimeState = .connecting
        statusMessage = "Connecting..."
        postStateChanged()

        let eng = DisplayEngine { [weak self] status in
            Task { @MainActor in
                guard let self, self.engineGeneration == generation,
                      self.pauseReason == nil
                else { return }
                let prev = self.isConnected
                let previousMessage = self.statusMessage
                self.isConnected = status.connected
                self.deviceInfo = status.deviceInfo ?? self.deviceInfo
                self.statusMessage = status.message
                self.frameCount = status.frameCount
                self.lastFrameSize = status.lastFrameSize
                self.customScriptSnapshot = status.customScriptSnapshot
                self.runtimeState = status.state

                // Log state changes + post notification for UI refresh
                if status.connected != prev {
                    log("[*] LCD \(status.connected ? "connected" : "disconnected")")
                }
                if status.connected != prev || status.message != previousMessage {
                    self.postStateChanged()
                }
            }
        }
        engine = eng
        eng.start(
            set: preferences.currentSet,
            brightness: preferences.brightness,
            performanceMode: preferences.performanceMode,
            rotate: preferences.rotateDisplay,
            customScript: preferences.customScriptConfiguration,
            language: preferences.language,
            customScriptFontMode: preferences.customScriptFontMode,
            countCachedTokens: preferences.countCachedTokens,
            displayOptions: preferences.displayOptions)
    }

    func stop() {
        engineGeneration = nil
        engine?.stop()
        engine = nil
        isConnected = false
        statusMessage = "Stopped"
        runtimeState = .stopped
        pauseReason = nil
        frameCount = 0
        lastFrameSize = 0
        customScriptSnapshot = .disabled
        postStateChanged()
    }

    func pauseDisplay(reason: DisplayPauseReason) {
        guard pauseReason != .manual || reason == .manual else { return }
        engineGeneration = nil
        engine?.stop()
        engine = nil
        isConnected = false
        pauseReason = reason
        runtimeState = .paused(reason)
        statusMessage = reason.internalStatusMessage
        frameCount = 0
        lastFrameSize = 0
        customScriptSnapshot = .disabled
        log("[App] Display output paused (\(reason.rawValue))")
        postStateChanged()
    }

    func resumeDisplay() {
        guard pauseReason != nil else {
            if engine == nil { start() }
            return
        }
        pauseReason = nil
        runtimeState = .connecting
        statusMessage = "Resuming..."
        log("[App] Resuming display output")
        postStateChanged()
        start()
    }

    func connect() {
        guard !isPaused else { return }
        if engine == nil {
            start()
            return
        }
        engine?.reconnect()
    }

    func disconnect() {
        engineGeneration = nil
        engine?.stop()
        engine = nil
        isConnected = false
        statusMessage = "Disconnected"
        runtimeState = .disconnected
        frameCount = 0
        customScriptSnapshot = .disabled
        postStateChanged()
    }

    /// Called when user changes display set, brightness, or interval
    func applySettings() {
        engine?.updateSettings(
            set: preferences.currentSet,
            brightness: preferences.brightness,
            performanceMode: preferences.performanceMode,
            rotate: preferences.rotateDisplay,
            customScript: preferences.customScriptConfiguration,
            language: preferences.language,
            customScriptFontMode: preferences.customScriptFontMode,
            countCachedTokens: preferences.countCachedTokens,
            displayOptions: preferences.displayOptions)
    }

    /// A new frame for the on-Mac preview window; nil when there is none yet
    /// or the window already shows the latest.
    func currentFrame() -> CGImage? {
        engine?.currentFrame()
    }

    func setPreviewActive(_ active: Bool) {
        engine?.setPreviewActive(active)
    }

    func runCustomScriptNow() {
        engine?.runCustomScriptNow()
    }

    /// Seeds the documentation-only Settings capture without starting USB or
    /// executing a script. The guard keeps this out of normal app behavior.
    func setDocumentationCustomScriptSnapshot(_ snapshot: CustomScriptSnapshot) {
        guard CommandLine.arguments.contains("--settings-snapshot") else { return }
        customScriptSnapshot = snapshot
    }

    private func postStateChanged() {
        NotificationCenter.default.post(name: .deviceStateChanged, object: self)
    }

}

// MARK: - Engine Status

struct EngineStatus: Sendable {
    /// The engine's own view of what it is doing. Carried explicitly because
    /// AppState used to recover it by substring-matching `message` for
    /// "connecting"/"error"/"failed" — which silently coupled the state machine
    /// to user-visible English wording.
    let state: AppRuntimeState
    let deviceInfo: DeviceInfo?
    let message: String
    let frameCount: Int
    let lastFrameSize: Int
    let customScriptSnapshot: CustomScriptSnapshot

    var connected: Bool { state == .running }
}

// MARK: - Display Engine (runs entirely off main thread)

final class DisplayEngine: @unchecked Sendable {

    private let statusCallback: @Sendable (EngineStatus) -> Void
    /// The frame loop lives on this queue, and how punctually its sleeps end
    /// depends on the QoS it happens to run at: measured on an M4 Pro, a
    /// user-initiated thread wakes about 3 ms after its deadline and a
    /// utility one about 36 ms after — most of a frame at the film cadence.
    /// Work reaches this queue from the main thread, from the IOKit hotplug
    /// queue and from wake notifications, so the class is pinned here rather
    /// than inherited from whichever of those got there first.
    private let usbQueue = DispatchQueue(
        label: "com.thermalvision.usb", qos: .userInitiated)
    private var device: USBDevice?
    private var hotplug: USBHotplug?

    // `enabled` and `running` are read and written from the main thread
    // (start/stop), from usbQueue (the frame loop) and from the IOKit hotplug
    // queue. As plain Bools that was a data race which @unchecked Sendable hid
    // from the compiler; the computed wrappers keep every call site unchanged.
    private let enabledFlag = Atomic<Bool>(false)
    private let runningFlag = Atomic<Bool>(false)

    private var enabled: Bool {
        get { enabledFlag.load(ordering: .acquiring) }
        set { enabledFlag.store(newValue, ordering: .releasing) }
    }

    private var running: Bool {
        get { runningFlag.load(ordering: .acquiring) }
        set { runningFlag.store(newValue, ordering: .releasing) }
    }

    /// Whether the frame loop is between its first frame and the last one's
    /// acknowledgement. Guarded by `loopState`; `stop()` waits on it.
    private let loopState = NSCondition()
    private var loopActive = false
    /// Signalled by `stop()` to cut short the frame loop's idle sleep.
    private let stopSignal = DispatchSemaphore(value: 0)

    private var frameCount = 0
    private var lastFrameSize = 0
    private let observerLock = NSLock()
    private var workspaceObservers: [NSObjectProtocol] = []

    // Settings (atomically accessed)
    private var currentSet: DisplaySet = .systemMonitor
    private var brightness: Int = 5
    private var performanceMode: PerformanceMode = .balanced
    private var rotateDisplay: Bool = false
    private var customScript = CustomScriptConfiguration.disabled
    private var customScriptFontMode: CustomScriptFontMode = .automatic
    private var language: AppLanguage = .simplifiedChinese
    private var countCachedTokens = true
    private var displayOptions = DisplayOptions()
    private var previewActive = false

    private var lastProgressStatusAt = Date.distantPast

    /// Set MACTR_CADENCE_LOG to have the frame loop log, every ten seconds,
    /// how many panel refreshes each frame stayed up. At 24 fps every frame
    /// should read "2×"; a "3×" is a frame that reached the panel too late.
    private let logsCadence =
        ProcessInfo.processInfo.environment["MACTR_CADENCE_LOG"] != nil

    // Renderers
    private let monitorRenderer = MonitorRenderer()
    /// Owned by the frame loop; keeps the panel-ready raster between frames.
    private let frameEncoder = PanelFrameEncoder()

    init(statusCallback: @escaping @Sendable (EngineStatus) -> Void) {
        self.statusCallback = statusCallback
    }

    func start(
        set: DisplaySet,
        brightness: Int,
        performanceMode: PerformanceMode,
        rotate: Bool,
        customScript: CustomScriptConfiguration,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode,
        countCachedTokens: Bool,
        displayOptions: DisplayOptions
    ) {
        enabled = true
        self.currentSet = set
        self.brightness = brightness
        self.performanceMode = performanceMode
        self.rotateDisplay = rotate
        self.customScript = customScript
        self.customScriptFontMode = customScriptFontMode
        self.language = language
        self.countCachedTokens = countCachedTokens
        self.displayOptions = displayOptions
        monitorRenderer.configure(
            performanceMode: performanceMode,
            customScript: customScript,
            language: language,
            customScriptFontMode: customScriptFontMode,
            countCachedTokens: countCachedTokens,
            displayOptions: displayOptions)

        usbQueue.async { [weak self] in
            guard let self else { return }
            // Start background metrics collection (primes before returning)
            self.monitorRenderer.startMetrics()
            self.setupHotplug()
            self.connectAndRun()
        }
    }

    func stop() {
        enabled = false
        running = false
        monitorRenderer.stopMetrics()
        removeWorkspaceObservers()

        // Let the frame on the wire finish before the caller moves on — to
        // quitting, most of all. A panel whose last frame was sent but whose
        // acknowledgement was never read refuses everything until someone
        // reads it, and at 24 fps a frame is in flight most of the time. The
        // loop is out within a frame; the limit is for a panel that has
        // stopped answering.
        stopSignal.signal()
        let deadline = Date().addingTimeInterval(0.5)
        loopState.lock()
        while loopActive, loopState.wait(until: deadline) {}
        loopState.unlock()

        usbQueue.async { [weak self] in
            self?.hotplug?.stop()
            self?.hotplug = nil
            self?.device?.close()
            self?.device = nil
        }
    }

    func reconnect() {
        usbQueue.async { [weak self] in
            guard let self, self.enabled else { return }
            self.connectAndRun()
        }
    }

    /// A new frame for the on-Mac preview window, or nil if it already shows
    /// the latest. While the LCD is connected this is the frame last sent to
    /// it; while disconnected, preview rendering is the only producer.
    func currentFrame() -> CGImage? {
        if running {
            // Snapshotted on demand. The frame loop used to make an image of
            // every frame in case this was called; it is called only while
            // the preview window is open. nil when nothing new was drawn.
            return monitorRenderer.latestImageForPreview()
        }
        guard previewActive else { return nil }
        monitorRenderer.startMetrics()
        return monitorRenderer.renderForPreview()
    }

    func updateSettings(
        set: DisplaySet,
        brightness: Int,
        performanceMode: PerformanceMode,
        rotate: Bool,
        customScript: CustomScriptConfiguration,
        language: AppLanguage,
        customScriptFontMode: CustomScriptFontMode,
        countCachedTokens: Bool,
        displayOptions: DisplayOptions
    ) {
        log("[Engine] Settings updated: set=\(set.rawValue), brightness=\(brightness), performance=\(performanceMode.rawValue), rotate=\(rotate), cachedTokens=\(countCachedTokens)")
        self.currentSet = set
        self.brightness = brightness
        self.performanceMode = performanceMode
        self.rotateDisplay = rotate
        self.customScript = customScript
        self.customScriptFontMode = customScriptFontMode
        self.language = language
        self.countCachedTokens = countCachedTokens
        self.displayOptions = displayOptions
        monitorRenderer.configure(
            performanceMode: performanceMode,
            customScript: customScript,
            language: language,
            customScriptFontMode: customScriptFontMode,
            countCachedTokens: countCachedTokens,
            displayOptions: displayOptions)
    }

    func setPreviewActive(_ active: Bool) {
        usbQueue.async { [weak self] in
            guard let self else { return }
            self.previewActive = active
            if active, !self.running {
                self.monitorRenderer.startMetrics()
            } else if !active, !self.running {
                self.monitorRenderer.stopMetrics()
            }
        }
    }

    func runCustomScriptNow() {
        monitorRenderer.runCustomScriptNow()
    }

    // MARK: - Private (all on usbQueue)

    /// The sole connection driver on usbQueue: establish a link, stream frames
    /// until it drops, back off, retry — as a loop.
    ///
    /// This used to be mutual recursion (connectAndRun → runFrameLoop →
    /// connectAndRun on a send error), so every reconnect cycle pushed two
    /// stack frames that never unwound. On a flaky cable that grows without
    /// bound for as long as the app runs.
    private func connectAndRun() {
        guard enabled, !running else { return }

        var backoff: TimeInterval = 5
        while enabled {
            switch establishConnection() {
            case .connected(let device, let info):
                backoff = 5
                // Returns only once the link drops or the engine is stopped.
                runFrameLoop(device: device, info: info)
            case .busy:
                // Fall through to the backoff below and try again. Quitting the
                // app that holds the panel used to leave MacTR disconnected
                // until the user toggled it or replugged, because nothing in
                // the system announces a released USB interface.
                break
            case .unavailable:
                return
            }

            guard enabled else { return }
            log("[Engine] Will retry connection in \(Int(backoff))s...")
            Thread.sleep(forTimeInterval: backoff)
            backoff = min(backoff * 2, 60)
        }
    }

    /// Opens the device and completes the handshake.
    ///
    /// Returns nil when there is nothing worth retrying against right now — no
    /// device, or another process owns it. Hotplug and wake notifications call
    /// back in when that changes, so spinning here would only burn power.
    private enum ConnectionAttempt {
        case connected(device: USBDevice, info: DeviceInfo)
        /// Nothing to connect to, or something that will not fix itself by
        /// waiting. Plugging the panel back in raises a hotplug event, so the
        /// engine can go dormant instead of polling.
        case unavailable
        /// The panel is present but another process owns it. Whoever holds it
        /// letting go produces no USB event at all, so nothing will ever wake
        /// us — this is the one case that has to be retried on a timer.
        case busy
    }

    private func establishConnection() -> ConnectionAttempt {
        // Metrics may have been stopped on a previous disconnect or on sleep.
        monitorRenderer.startMetrics()

        device?.close()
        device = nil
        frameCount = 0

        postStatus(.connecting, message: "Connecting...")

        let dev = USBDevice()
        do {
            try dev.open()
        } catch {
            // Mapping preserved from the old substring matching: a missing or
            // busy device is not an error state, an unexpected failure is.
            let message: String
            let state: AppRuntimeState
            let outcome: ConnectionAttempt
            switch error {
            case USBError.deviceNotFound:
                message = "Device not found"
                state = .disconnected
                outcome = .unavailable
            case USBError.deviceBusy:
                message = "Device busy (another app?)"
                state = .disconnected
                outcome = .busy
            default:
                message = "Error: \(error)"
                state = .error(message)
                outcome = .unavailable
            }
            postStatus(state, message: message)
            if !previewActive { monitorRenderer.stopMetrics() }
            return outcome
        }

        do {
            let info = try LYProtocol.handshake(device: dev)
            device = dev
            postStatus(.running, deviceInfo: info,
                       message: "Connected (\(info.width)x\(info.height))")
            return .connected(device: dev, info: info)
        } catch {
            dev.close()
            postStatus(.error("Handshake failed"), message: "Handshake failed")
            return .unavailable
        }
    }

    private func runFrameLoop(device: USBDevice, info: DeviceInfo) {
        running = true
        // Clearing on every exit path — including "enabled went false" — keeps a
        // later connectAndRun() from being blocked by its own `!running` guard.
        defer { running = false }
        // Metrics already collecting in background via startMetrics()

        // Frames leave on the transmitter's thread, not this one, so that the
        // next frame can be drawn while the last is still on the wire. The
        // panel's 24 fps leaves no room to do the two in turn: see
        // FrameTransmitter.
        let transmitter = FrameTransmitter(measuresCadence: logsCadence) { jpeg in
            try LYProtocol.sendFrame(device: device, jpegData: jpeg)
        }
        loopState.lock()
        loopActive = true
        loopState.unlock()
        defer {
            loopState.lock()
            loopActive = false
            loopState.broadcast()
            loopState.unlock()
        }
        // Whoever ended the loop closes the device next, on this queue.
        // Nothing may still be writing to it by then. (Runs before the block
        // above: `stop()` is told the loop is over only once this has.)
        defer { try? transmitter.drain() }

        var pacer = FramePacer()
        let sleeper = PreciseSleeper()
        func uptime() -> Double {
            Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
        }
        var cadenceLoggedAt = uptime()

        while running && enabled {
            // Adaptive frame rate. The panel refreshes at 48 Hz, and the
            // dashboard's data changes about once a second, so the loop runs at
            // a film cadence (48 Hz ÷ 2) only while something is actually
            // moving — an agent working or waiting, the fan turning — and
            // otherwise ticks once per clock second. See FrameCadence.
            let frameStart = uptime()
            let frameStartWall = Date().timeIntervalSince1970
            let frameInterval = (currentSet == .systemMonitor)
                ? monitorRenderer.preferredFrameInterval()
                : performanceMode.idleFrameInterval

            // autoreleasepool forces CG raster data / CGImage release each frame
            // Without this, Core Graphics caches hundreds of 3.6MB images → GB leak
            autoreleasepool {
                let set = currentSet
                let bright = brightness
                // The handshake reports how this panel is mounted, and the
                // "Rotate 180°" switch is for panels mounted the other way up,
                // so the two XOR together. Until now needsRotation was parsed
                // and then never read.
                let rotate180 = info.needsRotation != rotateDisplay

                // At the panel's ceiling a frame has a refresh to catch, and
                // is drawn while the one before it is still being sent.
                let panelPaced = MotionTiming.isPanelPaced(frameInterval)
                let jpeg: Data?

                switch set {
                case .systemMonitor:
                    let absorbed = monitorRenderer.renderFrame { frame in
                        frameEncoder.absorb(
                            frame, brightness: bright, rotate180: rotate180)
                    }
                    jpeg = absorbed == true
                        ? frameEncoder.jpeg(
                            maxQuality: panelPaced
                                ? JPEGEncoder.motionQuality
                                : JPEGEncoder.stillQuality)
                        : nil
                }

                if let jpeg {
                    if let lead = MotionTiming.sendLead(for: frameInterval) {
                        sleeper.sleep(frameStart + lead - uptime())
                    }
                    do {
                        // Returns when the frame before this one has been
                        // acknowledged and this one has started on its way —
                        // which, back to back, is what keeps the loop in step
                        // with the panel. Any slower and nothing will follow
                        // in time to learn what became of this frame, so wait
                        // for it here.
                        try transmitter.send(jpeg)
                        if !panelPaced { try transmitter.drain() }
                        frameCount += 1
                        lastFrameSize = jpeg.count
                        if frameCount == 1 {
                            log("[OK] Active! ~\(jpeg.count / 1024)KB/frame")
                        }
                        postStatus(.running, message: "Active")
                    } catch let error as LYError {
                        // A rejected frame is our problem, not the device's.
                        // Tearing the connection down here would report a
                        // disconnect the user cannot act on, then reconnect
                        // straight back into the same bad frame, forever.
                        log("[ERROR] Frame rejected, skipping it: \(error)")
                    } catch {
                        log("[ERROR] Frame send failed: \(error)")
                        self.device?.close()
                        self.device = nil
                        postStatus(
                            .error("Disconnected (send error)"),
                            message: "Disconnected (send error)")
                        // Drop out of the frame loop and let connectAndRun()
                        // own the backoff and reconnect. (`return` here only
                        // leaves the autoreleasepool closure, so clearing
                        // `running` is what actually ends the loop.)
                        running = false
                        return
                    }
                }
            }  // autoreleasepool

            // Sleep only the remaining time until the next frame is due. If
            // the work took longer than the interval, the pacer returns 0 and
            // the next frame goes out immediately, without cascading catch-up.
            let delay = pacer.delay(
                interval: MotionTiming.timerInterval(for: frameInterval),
                frameStart: frameStart,
                frameStartWall: frameStartWall,
                now: uptime())
            if frameInterval < FramePacer.alignThreshold {
                // Animation: which refresh a frame lands on is decided here.
                sleeper.sleep(delay)
            } else if delay > 0 {
                // Idle, for up to two seconds: `stop()` must not have to wait
                // that out, so this is the one sleep it can interrupt.
                _ = stopSignal.wait(timeout: .now() + delay)
            }

            if logsCadence, uptime() - cadenceLoggedAt >= 10 {
                cadenceLoggedAt = uptime()
                let holds = transmitter.takeHolds()
                if !holds.isEmpty {
                    log("[Cadence] refreshes per frame: "
                        + FrameTransmitter.describe(holds: holds))
                }
            }
        }
    }

    private func setupHotplug() {
        let hp = USBHotplug()

        hp.onConnect = { [weak self] in
            guard let self else { return }
            self.usbQueue.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self, self.enabled, !self.running else { return }
                log("[Hotplug] Attempting reconnect...")
                self.monitorRenderer.startMetrics()
                self.connectAndRun()
            }
        }

        hp.onDisconnect = { [weak self] in
            guard let self, self.enabled else { return }
            log("[Hotplug] Device removed")
            // Deliberately set from the hotplug queue, not usbQueue: the frame
            // loop is occupying usbQueue and clearing this flag is the only
            // thing that makes it return. Safe now that it is atomic.
            self.running = false
            // Everything else touches usbQueue-owned state, so it goes through
            // the queue — `previewActive` in particular was being read here.
            self.usbQueue.async { [weak self] in
                guard let self else { return }
                self.device?.close()
                self.device = nil
                if !self.previewActive {
                    self.monitorRenderer.stopMetrics()
                }
                self.postStatus(.disconnected, message: "Disconnected (unplugged)")
            }
        }

        hp.start()
        hotplug = hp

        // Watch for macOS wake from sleep — USB needs reconnect after sleep
        // MUST register on main thread for NSWorkspace notifications to fire
        DispatchQueue.main.async { [weak self] in
            guard let self, self.enabled else { return }
            let center = NSWorkspace.shared.notificationCenter

            let wakeObserver = center.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self, self.enabled else { return }
                log("[Wake] macOS woke from sleep — reconnecting in 3s...")
                self.usbQueue.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                    guard let self, self.enabled else { return }
                    self.running = false
                    self.device?.close()
                    self.device = nil
                    log("[Wake] Attempting reconnect...")
                    self.connectAndRun()
                }
            }

            let screenObserver = center.addObserver(
                forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self, self.enabled else { return }
                if !self.running {
                    log("[Wake] Screens woke — reconnecting in 2s...")
                    self.usbQueue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                        guard let self, self.enabled, !self.running else { return }
                        self.connectAndRun()
                    }
                }
            }

            self.observerLock.lock()
            self.workspaceObservers.append(contentsOf: [wakeObserver, screenObserver])
            self.observerLock.unlock()
        }
    }

    private func removeWorkspaceObservers() {
        observerLock.lock()
        let observers = workspaceObservers
        workspaceObservers.removeAll()
        observerLock.unlock()

        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver)
    }

    private func postStatus(
        _ state: AppRuntimeState,
        deviceInfo: DeviceInfo? = nil,
        message: String
    ) {
        // Checked before the status is built: this runs once per frame, and at
        // an animation cadence all but one call a second ends right here.
        if state == .running, message == "Active" {
            let now = Date()
            guard now.timeIntervalSince(lastProgressStatusAt) >= 1 else { return }
            lastProgressStatusAt = now
        }
        let status = EngineStatus(
            state: state,
            deviceInfo: deviceInfo,
            message: message,
            frameCount: frameCount,
            lastFrameSize: lastFrameSize,
            customScriptSnapshot: monitorRenderer.customScriptSnapshot())
        statusCallback(status)
    }
}
