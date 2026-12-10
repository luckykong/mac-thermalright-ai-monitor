// FrameCadence.swift — how often the dashboard needs redrawing, and why
//
// The panel refreshes at 48 Hz. Everything about frame timing follows from
// that one number and from what happens to be moving on screen.

import Foundation

/// What the Thermalright panel can show, and the animation timing that
/// follows from it.
enum MotionTiming {
    /// The panel refreshes 48 times a second. Frames sent faster than that are
    /// never seen, and a frame rate that does not divide it evenly is shown
    /// with uneven holds.
    static let panelRefreshHz = 48.0

    /// One frame at the film cadence: 48 Hz ÷ 2. It is also the fastest the
    /// panel accepts frames at all — see `FrameTransmitter`.
    static let cinemaInterval = 2 / panelRefreshHz

    /// Whether frames this far apart are as fast as the panel takes them. At
    /// that cadence the panel is the clock: it acknowledges a frame every two
    /// refreshes, and the frame loop sends the next one when it answers.
    static func isPanelPaced(_ interval: Double) -> Bool {
        interval <= cinemaInterval * 1.001
    }

    /// The interval the host's own timer runs at for a wanted cadence.
    ///
    /// Below the panel's ceiling the timer is the cadence. At the ceiling it
    /// only has to keep out of the way. Two clocks that both say 41.7 ms
    /// drift apart, and a host timer running even microseconds slow would
    /// start each transfer a little later than the last until one missed its
    /// refresh, over and over. Running it 2% fast leaves the loop always
    /// waiting on the panel rather than the panel on the loop, and still caps
    /// the rate for a panel that does not hold its acknowledgements back.
    static func timerInterval(for interval: Double) -> Double {
        isPanelPaced(interval) ? interval * 0.98 : interval
    }

    /// How long after a frame was started it is sent, for the animation
    /// cadences slower than the panel's ceiling; nil where that is not timed.
    ///
    /// Sent the moment it is ready, a frame leaves anywhere from 5 to 30 ms
    /// after it was started, depending on how much had to be redrawn — a
    /// spread wider than the 20.8 ms between refreshes, so frames started
    /// evenly would still land unevenly. Holding each one until a fixed
    /// moment makes them arrive as evenly as they were started. One film
    /// frame is longer than any frame takes to prepare.
    static func sendLead(for interval: Double) -> Double? {
        isPanelPaced(interval) || interval >= FramePacer.alignThreshold
            ? nil : cinemaInterval
    }

    /// The furthest the fan rotor may turn between two frames, in turns. Its
    /// four blades repeat every quarter turn; past half of that the eye reads
    /// the rotation as running backwards. A twelfth of a turn (30°) leaves
    /// margin for a late frame.
    static let maxRotorStepTurns = 1.0 / 12
}

/// How fast the dashboard currently needs redrawing.
enum FrameCadence: Equatable, Sendable {
    /// Nothing moves but the clock.
    case idle
    /// Only the fan rotor is turning.
    case fan
    /// An agent card's edge is breathing, or the card is blinking.
    case active

    static func of(
        agents: AgentsSnapshot?,
        fans: FanSnapshot?
    ) -> FrameCadence {
        // A busy CPU used to count as well — there was a mascot that threw
        // lightning when it was. Nothing on the panel moves for it now, so
        // a long compile no longer holds the panel at its animation rate.
        if agents?.isBusy ?? false { return .active }
        if fans?.isSpinning ?? false { return .fan }
        return .idle
    }
}

/// A sleep that ends when it says it will.
///
/// `Thread.sleep` lets the system batch timers, and wakes anything up to 10 ms
/// late for it — half a panel refresh (`mach_wait_until`, `usleep` and a
/// semaphore timeout do the same; thread priority makes no difference).
/// Between frames a second apart that is nothing. Between animation frames it
/// decides which refresh each one lands on, and so whether it stays up as
/// long as its neighbours. A strict timer wakes within 0.2 ms.
///
/// Not thread-safe; one per thread that sleeps.
final class PreciseSleeper {
    private let timer: DispatchSourceTimer
    private let woken = DispatchSemaphore(value: 0)

    init() {
        timer = DispatchSource.makeTimerSource(
            flags: .strict,
            queue: DispatchQueue(label: "com.mactr.precise-sleep", qos: .userInteractive))
        timer.setEventHandler { [woken] in woken.signal() }
        timer.activate()
    }

    deinit {
        timer.cancel()
    }

    func sleep(_ seconds: Double) {
        guard seconds > 0 else { return }
        timer.schedule(deadline: .now() + seconds, leeway: .nanoseconds(0))
        woken.wait()
    }
}

/// Decides how long the frame loop sleeps between frames.
///
/// Two regimes, because they want opposite things:
///
/// - **Animating.** Frames are scheduled a fixed interval apart on the
///   monotonic clock, from when each was *due* rather than when it finished,
///   so the cost of drawing a frame does not stretch the cadence. A frame that
///   overruns is followed immediately by the next one, with no attempt to
///   catch up — a burst of late frames would look worse than one long one.
///
/// - **Idle.** The only thing changing is the clock's seconds, so frames are
///   tied to the wall clock instead: one just after each tick. Free-running at
///   one frame a second lands at an arbitrary phase, and a phase near the tick
///   shows a second twice and then skips one.
struct FramePacer {
    /// Intervals at least this long are aligned to the wall clock.
    static let alignThreshold = 0.4

    /// How far past the tick an aligned frame is drawn, so that timer jitter
    /// cannot land it on the wrong side.
    static let tickOffset = 0.02

    /// Monotonic time, in seconds, at which the frame after the last call is
    /// due — i.e. when the frame now being drawn was scheduled for.
    private var due: Double?

    /// Seconds to sleep before the next frame.
    ///
    /// - Parameters:
    ///   - interval: the cadence wanted between this frame and the next.
    ///   - frameStart: monotonic time this frame began drawing.
    ///   - frameStartWall: wall-clock time this frame began drawing.
    ///   - now: monotonic time after the frame was sent.
    mutating func delay(
        interval: Double,
        frameStart: Double,
        frameStartWall: Double,
        now: Double
    ) -> Double {
        let next: Double
        if interval >= Self.alignThreshold {
            let tick = ((frameStartWall / interval).rounded(.down) + 1) * interval
            next = frameStart + (tick + Self.tickOffset - frameStartWall)
        } else {
            next = (due ?? frameStart) + interval
        }
        guard next > now else {
            due = now
            return 0
        }
        due = next
        return next - now
    }
}
