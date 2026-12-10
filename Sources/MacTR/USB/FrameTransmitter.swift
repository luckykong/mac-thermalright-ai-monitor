// FrameTransmitter.swift — sends frames to the panel off the frame loop's thread
//
// Measured on a 1920×480 panel (PM 65) with `--benchmark --repeat-frame`:
//
//   • The panel refreshes at 48 Hz and takes a new frame on every other
//     refresh, no faster. However small a frame is and however early it
//     arrives, the acknowledgement comes two refreshes after the previous
//     one. 24 fps is the panel's ceiling, not a preference of ours.
//   • A frame travels at about 9 MB/s: 25–32 ms for the 210–250 KB a
//     dashboard frame weighs, and the slower end of that while the panel is
//     still decoding the frame before.
//   • A frame that has not completely arrived some 3 ms before that second
//     refresh waits for the third, and the picture before it stays up half as
//     long again. Starting a 247 KB transfer 4 ms after the acknowledgement
//     already loses 2% of frames this way; 12 ms after, two thirds.
//
// So the transfer alone takes most of the 41.7 ms between acknowledgements,
// and whatever the host spends drawing and encoding a frame before sending it
// comes straight out of what is left. Sending each frame after drawing it,
// between a tenth and nine tenths of them missed their slot, depending on how
// much was moving.

import Foundation

/// Puts frames on the wire one after another on a thread of its own, so the
/// frame loop can draw and encode the next frame while this one is in flight,
/// and so the next transfer starts the instant this one is acknowledged.
final class FrameTransmitter: @unchecked Sendable {
    private let transmit: @Sendable (Data) throws -> Void
    /// Serial, so a frame queued behind the one in flight starts on the same
    /// thread the moment that one returns — no wake-up in between, which
    /// matters when a few milliseconds decide whether the frame is on time.
    private let queue = DispatchQueue(
        label: "com.mactr.usb.transmit", qos: .userInitiated)

    // Everything below is guarded by `condition`.
    private let condition = NSCondition()
    private var submitted = 0
    private var completed = 0
    private var failure: Error?
    /// Frames numbered up to this are dropped unsent: they were queued behind
    /// one that failed, before anyone could be told that it had.
    private var discardThrough = 0

    private let measuresCadence: Bool
    private let clock: @Sendable () -> Double
    private var lastAcknowledgement: Double?
    private var holds: [Int: Int] = [:]

    /// - Parameters:
    ///   - measuresCadence: keep count of how long each frame stayed up, for
    ///     `takeHolds()`.
    ///   - clock: monotonic seconds, read as each frame is acknowledged.
    ///   - transmit: sends one frame and returns once the panel has
    ///     acknowledged it. Called on the transmitter's own thread.
    init(
        measuresCadence: Bool = false,
        clock: @escaping @Sendable () -> Double = FrameTransmitter.uptime,
        transmit: @escaping @Sendable (Data) throws -> Void
    ) {
        self.measuresCadence = measuresCadence
        self.clock = clock
        self.transmit = transmit
    }

    /// Queue `frame` behind the one in flight, then wait for that earlier
    /// frame to be acknowledged.
    ///
    /// Returning at that moment is what paces a caller sending back to back:
    /// `frame` is starting its transfer, and the caller has until it is
    /// acknowledged to prepare the one after.
    ///
    /// Throws what became of an earlier frame, if it failed. `frame` itself
    /// is then not sent; the caller decides whether to carry on. A transfer
    /// that fails at once can be over before this returns, and is then
    /// reported here rather than by the next call — once either way.
    func send(_ frame: Data) throws {
        condition.lock()
        submitted += 1
        let number = submitted
        // A failure nobody has been told about yet takes this frame with it.
        if failure != nil { discardThrough = number }
        condition.unlock()

        queue.async { [self] in
            condition.lock()
            let discarded = number <= discardThrough
            condition.unlock()

            var error: Error?
            if !discarded {
                do { try transmit(frame) } catch let caught { error = caught }
            }
            let finished = clock()

            condition.lock()
            completed = number
            if let error {
                failure = failure ?? error
                discardThrough = submitted
                lastAcknowledgement = nil
            } else if !discarded, measuresCadence {
                if let last = lastAcknowledgement {
                    let refreshes = ((finished - last) * MotionTiming.panelRefreshHz)
                        .rounded()
                    holds[Int(min(refreshes, 99)), default: 0] += 1
                }
                lastAcknowledgement = finished
            }
            condition.broadcast()
            condition.unlock()
        }

        try wait(until: number - 1)
    }

    /// Wait until nothing is in flight. Call before closing the device, and
    /// after a frame that nothing will follow soon enough to report on.
    func drain() throws {
        condition.lock()
        let last = submitted
        condition.unlock()
        try wait(until: last)
    }

    /// How many panel refreshes passed between one acknowledgement and the
    /// next — the key — and how many frames that was true of, since the last
    /// call. Sent back to back, this is how long each frame stayed on screen.
    func takeHolds() -> [Int: Int] {
        condition.lock()
        defer {
            holds.removeAll()
            condition.unlock()
        }
        return holds
    }

    /// "2× 238  3× 2", shortest hold first.
    static func describe(holds: [Int: Int]) -> String {
        holds.sorted { $0.key < $1.key }
            .map { "\($0.key)× \($0.value)" }
            .joined(separator: "  ")
    }

    private func wait(until number: Int) throws {
        condition.lock()
        while completed < number { condition.wait() }
        let error = failure
        failure = nil
        condition.unlock()
        if let error { throw error }
    }

    static func uptime() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }
}
