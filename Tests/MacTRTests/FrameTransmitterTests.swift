import Foundation
import Testing
@testable import MacTR

/// What the fake panel was asked to send, in order. Appended to on the
/// transmitter's thread and read once it has drained.
private final class Wire: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [UInt8] = []

    func record(_ frame: Data) {
        lock.lock()
        frames.append(frame[0])
        lock.unlock()
    }

    var sent: [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return frames
    }
}

private struct PanelGone: Error {}

private func frame(_ id: UInt8) -> Data { Data([id]) }

@Suite("Frame transmitter")
struct FrameTransmitterTests {

    @Test("Frames leave in the order they were sent")
    func framesLeaveInOrder() throws {
        let wire = Wire()
        let transmitter = FrameTransmitter { wire.record($0) }
        for id in UInt8(1)...40 { try transmitter.send(frame(id)) }
        try transmitter.drain()
        #expect(wire.sent == Array(1...40))
    }

    /// The pacing the frame loop relies on: `send` hands over a frame and
    /// comes back when the one before it is done, not sooner and not after
    /// its own.
    @Test("Sending waits for the frame before, not for its own")
    func sendWaitsForThePreviousFrame() throws {
        let wire = Wire()
        let firstMayFinish = DispatchSemaphore(value: 0)
        let secondStarted = DispatchSemaphore(value: 0)
        let secondMayFinish = DispatchSemaphore(value: 0)
        let transmitter = FrameTransmitter { frame in
            wire.record(frame)
            if frame[0] == 1 {
                firstMayFinish.wait()
            } else {
                secondStarted.signal()
                secondMayFinish.wait()
            }
        }

        // Nothing is in flight, so the first frame is taken without waiting.
        try transmitter.send(frame(1))

        let secondReturned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            try? transmitter.send(frame(2))
            secondReturned.signal()
        }
        // Still blocked: the first frame has not been acknowledged.
        #expect(secondReturned.wait(timeout: .now() + 0.2) == .timedOut)

        firstMayFinish.signal()
        // Released by the first frame's acknowledgement: its own transfer
        // cannot have finished, because nothing has let it.
        #expect(secondReturned.wait(timeout: .now() + 5) == .success)
        // And that transfer follows on the first's heels without being asked.
        #expect(secondStarted.wait(timeout: .now() + 5) == .success)
        #expect(wire.sent == [1, 2])

        secondMayFinish.signal()
        try transmitter.drain()
    }

    @Test("Draining waits for the frame in flight")
    func drainWaits() throws {
        let wire = Wire()
        let mayFinish = DispatchSemaphore(value: 0)
        let transmitter = FrameTransmitter { frame in
            mayFinish.wait()
            wire.record(frame)
        }
        try transmitter.send(frame(7))
        #expect(wire.sent.isEmpty)

        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { mayFinish.signal() }
        try transmitter.drain()
        #expect(wire.sent == [7])
        // Nothing left: returns at once, and has nothing to report.
        try transmitter.drain()
    }

    /// A frame is already queued behind the one that fails by the time anyone
    /// can know. It must not go out to a panel that has just stopped
    /// answering, and the failure must reach the caller exactly once.
    @Test("A failure takes the frame queued behind it and is reported once")
    func failureIsReportedOnce() throws {
        let wire = Wire()
        let firstMayFail = DispatchSemaphore(value: 0)
        let transmitter = FrameTransmitter { frame in
            if frame[0] == 1 {
                firstMayFail.wait()
                throw PanelGone()
            }
            wire.record(frame)
        }

        try transmitter.send(frame(1))
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { firstMayFail.signal() }
        #expect(throws: PanelGone.self) { try transmitter.send(frame(2)) }
        try transmitter.drain()
        #expect(wire.sent.isEmpty)

        // Told once, the caller may carry on.
        try transmitter.send(frame(3))
        try transmitter.drain()
        #expect(wire.sent == [3])
    }

    /// The failing transfers here are held until `send` has returned. Left to
    /// fail at once, one can be over before `send` looks, which then reports
    /// the frame's own failure — allowed, but not what these lines are about.
    @Test("A failure with nothing behind it surfaces when drained")
    func failureSurfacesOnDrain() throws {
        let mayFail = DispatchSemaphore(value: 0)
        let transmitter = FrameTransmitter { _ in
            mayFail.wait()
            throw PanelGone()
        }
        try transmitter.send(frame(1))
        mayFail.signal()
        #expect(throws: PanelGone.self) { try transmitter.drain() }

        // A frame sent before the failure was collected is dropped with it,
        // whether the failure was already on record when it was sent (the
        // usual order here, given the pause) or not yet.
        let wire = Wire()
        let secondMayFail = DispatchSemaphore(value: 0)
        let failing = FrameTransmitter { frame in
            if frame[0] == 1 {
                secondMayFail.wait()
                throw PanelGone()
            }
            wire.record(frame)
        }
        try failing.send(frame(1))
        secondMayFail.signal()
        Thread.sleep(forTimeInterval: 0.05)
        #expect(throws: PanelGone.self) { try failing.send(frame(2)) }
        try failing.drain()
        #expect(wire.sent.isEmpty)
    }

    /// A transfer that fails at once can be over before `send` returns.
    /// Whichever call hears of it first, it is heard of once.
    @Test("A frame that fails at once is still reported exactly once")
    func immediateFailureIsReportedOnce() {
        for _ in 0..<200 {
            let transmitter = FrameTransmitter { _ in throw PanelGone() }
            var reports = 0
            do { try transmitter.send(frame(1)) } catch { reports += 1 }
            do { try transmitter.drain() } catch { reports += 1 }
            #expect(reports == 1)
        }
    }

    /// The acknowledgements arrive on the panel's refresh ticks, so the gaps
    /// between them are how long each frame was shown.
    @Test("Holds are counted in panel refreshes between acknowledgements")
    func holdsAreCounted() throws {
        let refresh = 1 / MotionTiming.panelRefreshHz
        // Acknowledged at refreshes 0, 2, 4, 7 and 9, give or take jitter.
        let times = [0, 2, 4, 7, 9].map { Double($0) * refresh }
        let jitter = [0, 0.001, -0.002, 0.003, -0.001]
        let reading = Reading(zip(times, jitter).map { 100 + $0 + $1 })
        let transmitter = FrameTransmitter(
            measuresCadence: true, clock: { reading.next() }, transmit: { _ in })

        for id in UInt8(1)...5 { try transmitter.send(frame(id)) }
        try transmitter.drain()

        let holds = transmitter.takeHolds()
        #expect(holds == [2: 3, 3: 1])
        #expect(FrameTransmitter.describe(holds: holds) == "2× 3  3× 1")
        // Taken means gone.
        #expect(transmitter.takeHolds().isEmpty)
    }

    @Test("Nothing is counted unless asked for")
    func holdsAreOptional() throws {
        let transmitter = FrameTransmitter { _ in }
        for id in UInt8(1)...5 { try transmitter.send(frame(id)) }
        try transmitter.drain()
        #expect(transmitter.takeHolds().isEmpty)
    }
}

/// A scripted clock: each read returns the next time in the list.
private final class Reading: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: [Double]

    init(_ times: [Double]) { remaining = times }

    func next() -> Double {
        lock.lock()
        defer { lock.unlock() }
        return remaining.isEmpty ? 0 : remaining.removeFirst()
    }
}

@Suite("Panel pacing")
struct PanelPacingTests {

    @Test("Only the film cadence is paced by the panel")
    func panelPacedCadences() {
        #expect(MotionTiming.isPanelPaced(MotionTiming.cinemaInterval))
        #expect(MotionTiming.isPanelPaced(1.0 / 24))
        #expect(!MotionTiming.isPanelPaced(1.0 / 16))
        #expect(!MotionTiming.isPanelPaced(1.0 / 12))
        #expect(!MotionTiming.isPanelPaced(1))
    }

    /// At the panel's ceiling the host timer must come due before the panel
    /// answers, or the loop would drift late against it. Everywhere else the
    /// timer is the cadence and must be left alone.
    @Test("The host timer runs fast only where the panel is the clock")
    func timerInterval() {
        let film = MotionTiming.cinemaInterval
        #expect(MotionTiming.timerInterval(for: film) < film)
        #expect(MotionTiming.timerInterval(for: film) > film * 0.9)
        for interval in [1.0 / 12, 1.0 / 6, 0.5, 1, 2] {
            #expect(MotionTiming.timerInterval(for: interval) == interval)
        }
    }

    /// A frame held back for sending must still leave before the next one is
    /// started, in every mode that times its frames this way.
    @Test("Timed animation frames are sent a fixed, short while after they start")
    func sendLead() {
        #expect(MotionTiming.sendLead(for: MotionTiming.cinemaInterval) == nil)
        #expect(MotionTiming.sendLead(for: 1) == nil)
        #expect(MotionTiming.sendLead(for: FramePacer.alignThreshold) == nil)

        for mode in PerformanceMode.allCases {
            for cadence in [FrameCadence.idle, .fan, .active] {
                let interval = mode.frameInterval(for: cadence)
                guard let lead = MotionTiming.sendLead(for: interval) else { continue }
                #expect(lead > 0)
                #expect(lead <= interval / 2)
            }
        }
        #expect(MotionTiming.sendLead(for: 1.0 / 12) == MotionTiming.cinemaInterval)
    }

    @Test("A precise sleep lasts at least as long as asked, and no time for nothing")
    func preciseSleep() {
        let sleeper = PreciseSleeper()
        func uptime() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

        var start = uptime()
        sleeper.sleep(0.03)
        #expect(uptime() - start >= 0.03)

        // Reusable, and a second sleep is its own length.
        start = uptime()
        sleeper.sleep(0.02)
        #expect(uptime() - start >= 0.02)

        start = uptime()
        sleeper.sleep(0)
        sleeper.sleep(-1)
        #expect(uptime() - start < 0.01)
    }
}
