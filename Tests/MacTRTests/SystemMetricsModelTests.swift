import Testing
@testable import MacTR

struct SystemMetricsModelTests {
    @Test("Network counters calculate idle and burst traffic")
    func networkIdleAndBurst() {
        let previous = [
            4: NetworkInterfaceBytes(rx: 1_000, tx: 2_000),
            7: NetworkInterfaceBytes(rx: 500, tx: 800),
        ]
        let idle = NetworkRateCalculator.byteDelta(
            current: previous,
            previous: previous)
        #expect(idle.rx == 0)
        #expect(idle.tx == 0)

        let burst = NetworkRateCalculator.byteDelta(
            current: [
                4: NetworkInterfaceBytes(rx: 9_000, tx: 3_000),
                7: NetworkInterfaceBytes(rx: 1_500, tx: 4_800),
            ],
            previous: previous)
        #expect(burst.rx == 9_000)
        #expect(burst.tx == 5_000)
    }

    @Test("New interfaces and reset counters cannot create spikes")
    func networkInterfaceChanges() {
        let previous = [
            4: NetworkInterfaceBytes(rx: 10_000, tx: 20_000),
            7: NetworkInterfaceBytes(rx: 1_000, tx: 2_000),
        ]
        let delta = NetworkRateCalculator.byteDelta(
            current: [
                // Interface 4 reset both counters.
                4: NetworkInterfaceBytes(rx: 100, tx: 200),
                // Interface 7 continued normally.
                7: NetworkInterfaceBytes(rx: 1_250, tx: 2_500),
                // Interface 9 is new and establishes a baseline.
                9: NetworkInterfaceBytes(rx: 9_000_000, tx: 8_000_000),
            ],
            previous: previous)
        #expect(delta.rx == 250)
        #expect(delta.tx == 500)
    }

    @Test("Physical interface filter accepts en<N> only, not virtual interfaces")
    func physicalInterfaceNames() {
        func bytes(_ value: String) -> [CChar] { Array(value.utf8CString) }

        for physical in ["en0", "en1", "en2", "en15"] {
            #expect(
                NetworkInterfaceFilter.isPhysical(bytes(physical)),
                "\(physical) should be treated as a physical interface")
        }

        let virtual = [
            "lo0", "utun0", "utun3", "bridge0", "bridge100", "awdl0", "llw0",
            "ipsec0", "ppp0", "gif0", "stf0", "en", "enc0", "",
        ]
        for name in virtual {
            #expect(
                !NetworkInterfaceFilter.isPhysical(bytes(name)),
                "\(name) should not be treated as a physical interface")
        }
    }

    /// The chart used to be scaled to the tallest bar in its own window, so
    /// idle chatter filled it exactly as a download did.
    @Test("The network chart's scale is fixed and logarithmic")
    func networkBarScale() {
        #expect(Draw.networkBarShare(0) == 0)
        #expect(abs(Draw.networkBarShare(10_000) - 0.2) < 0.01)
        #expect(abs(Draw.networkBarShare(1_000_000) - 0.6) < 0.01)
        #expect(abs(Draw.networkBarShare(10_000_000) - 0.8) < 0.01)
        #expect(Draw.networkBarShare(100_000_000) == 1)
        #expect(Draw.networkBarShare(1_000_000_000) == 1)
    }

    @Test("Rates are written in three figures")
    func rateFormat() {
        #expect(Draw.formatBytesPerSec(0) == "0 B/s")
        #expect(Draw.formatBytesPerSec(7_040) == "7.0 KB/s")
        #expect(Draw.formatBytesPerSec(967_000) == "967 KB/s")
        #expect(Draw.formatBytesPerSec(25_800_000) == "25.8 MB/s")
        #expect(Draw.splitBytesPerSec(112_000_000) == ("112", "MB/s"))
    }

    /// Amber and red are for what needs looking at. They used to start at
    /// half load, so something on the panel was always amber.
    @Test("Colour is spent only on what needs attention")
    func statusLevels() {
        #expect(Color.level(forPercent: 79) == .normal)
        #expect(Color.level(forPercent: 80) == .warning)
        #expect(Color.level(forPercent: 95) == .critical)

        #expect(Color.level(forTemperature: 90) == .normal)
        #expect(Color.level(forTemperature: 91) == .warning)
        #expect(Color.level(forTemperature: 101) == .critical)

        #expect(Color.level(forPressure: 1) == .normal)
        #expect(Color.level(forPressure: 2) == .warning)
        #expect(Color.level(forPressure: 4) == .critical)

        // A quota is the other way up: what matters is how little is left.
        #expect(Color.level(forRemaining: 26) == .normal)
        #expect(Color.level(forRemaining: 25) == .warning)
        #expect(Color.level(forRemaining: 10) == .critical)
    }

    @Test("Fan percentage clamps and tolerates a missing maximum")
    func fanPercentage() {
        #expect(FanReading(
            name: "Left", currentRPM: 2_000, minRPM: 1_000, maxRPM: 4_000
        ).percentOfMax == 50)
        #expect(FanReading(
            name: "Fast", currentRPM: 5_000, minRPM: nil, maxRPM: 4_000
        ).percentOfMax == 100)
        #expect(FanReading(
            name: "Unknown", currentRPM: 2_000, minRPM: nil, maxRPM: nil
        ).percentOfMax == nil)
    }

    @Test("SMC float, fixed-point, unsigned, and signed encodings decode")
    func smcNumberEncodings() {
        let floatRaw = Float(2_180.5).bitPattern
        let littleEndianFloat = [
            UInt8(floatRaw & 0xff),
            UInt8((floatRaw >> 8) & 0xff),
            UInt8((floatRaw >> 16) & 0xff),
            UInt8((floatRaw >> 24) & 0xff),
        ]
        let decodedFloat = SMCNumberDecoder.decode(
            dataType: SMCNumberDecoder.fourCC("flt "),
            bytes: littleEndianFloat,
            floatLittleEndian: true)
        #expect(abs((decodedFloat ?? 0) - 2_180.5) < 0.01)

        #expect(SMCNumberDecoder.decode(
            dataType: SMCNumberDecoder.fourCC("fpe2"),
            bytes: [0x1f, 0x40],
            floatLittleEndian: true) == 2_000)
        #expect(SMCNumberDecoder.decode(
            dataType: SMCNumberDecoder.fourCC("sp78"),
            bytes: [0x34, 0x80],
            floatLittleEndian: true) == 52.5)
        #expect(SMCNumberDecoder.decode(
            dataType: SMCNumberDecoder.fourCC("ui16"),
            bytes: [0x00, 0x02],
            floatLittleEndian: true) == 2)
        #expect(SMCNumberDecoder.decode(
            dataType: SMCNumberDecoder.fourCC("si16"),
            bytes: [0xff, 0xfe],
            floatLittleEndian: true) == -2)
    }

    @Test("Fanless and unavailable states remain distinct")
    func fanAvailability() {
        let fanless = FanSnapshot(available: true, fans: [])
        let unavailable = FanSnapshot(available: false, fans: [])
        #expect(fanless.available)
        #expect(fanless.fans.isEmpty)
        #expect(!unavailable.available)
        #expect(unavailable.fans.isEmpty)
    }

    @Test("One, two, and many fans use a compact three-row presentation")
    func fanPresentationLimit() {
        let allFans = (1...5).map {
            FanReading(
                name: "Fan \($0)",
                currentRPM: Double(1_000 + $0 * 100),
                minRPM: 800,
                maxRPM: 4_000)
        }

        #expect(FanSnapshot(
            available: true, fans: Array(allFans.prefix(1))
        ).displayReadings().count == 1)
        #expect(FanSnapshot(
            available: true, fans: Array(allFans.prefix(2))
        ).displayReadings().count == 2)

        let many = FanSnapshot(available: true, fans: allFans)
        #expect(many.displayReadings().map(\.name) == ["Fan 1", "Fan 2", "Fan 3"])
        #expect(many.overflowCount() == 2)
    }
}
