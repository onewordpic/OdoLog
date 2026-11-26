import Foundation
import Testing
@testable import OdoLog

@Suite
struct GearEstimatorTests {
    /// km/h per 1000 rpm for a typical five/six-speed hatchback.
    private let ratios: [Double] = [8, 14.5, 22, 30, 38]

    private func trained() -> GearEstimator {
        var g = GearEstimator()
        for (i, r) in ratios.enumerated() {
            for k in 0..<40 {
                let rpm = 1500 + Double(k * 20 + i * 7)
                g.learn(speed: r * rpm / 1000, rpm: rpm, throttle: 25)
            }
        }
        return g
    }

    @Test
    func learnsOneBandPerGear() {
        #expect(trained().learnedGearCount == ratios.count)
    }

    @Test
    func identifiesEachGear() {
        let g = trained()
        for (i, r) in ratios.enumerated() {
            #expect(g.gear(speed: r * 2.2, rpm: 2200) == String(i + 1))
        }
    }

    @Test
    func idleWhileStoppedIsNeutral() {
        #expect(trained().gear(speed: 0, rpm: 800) == "N")
    }

    @Test
    func unmatchedRatioIsUnknownNotNeutral() {
        // 40 km/h at 850 rpm matches no gear (clutch in or coasting): unknown, not "N".
        #expect(trained().gear(speed: 40, rpm: 850) == nil)
    }

    @Test
    func lowRPMInGearStillCounts() {
        // Diesel lugging in 2nd at ~1000 rpm is still 2nd.
        #expect(trained().gear(speed: 14.5, rpm: 1000) == "2")
    }

    @Test
    func topGearLearnedFirstIsStillTopGear() {
        // Cruising teaches 5th before any other gear; it must not be shown as "1".
        var g = GearEstimator()
        for k in 0..<40 { g.learn(speed: 38 * (1.6 + Double(k) * 0.01), rpm: 1600 + Double(k * 10), throttle: 20) }
        #expect(g.gear(speed: 62, rpm: 1632) == "5")
    }

    @Test
    func unknownUntilEnoughSamples() {
        var g = GearEstimator()
        for _ in 0..<5 { g.learn(speed: 30, rpm: 2000, throttle: 20) }
        #expect(g.gear(speed: 30, rpm: 2000) == nil)
    }
}

@Suite
struct ELM327ParsingTests {
    @Test
    func decodesRPM() {
        let bytes = ELM327.payload("41 0C 1A F8\r", mode: 0x41, pid: 0x0C)
        #expect(bytes.flatMap { PID.rpm.decode($0) } == 1726)
    }

    @Test
    func decodesCANFaultCodes() {
        #expect(ELM327.parseDTCs("43 02 01 33 04 20\r", responseMode: 0x43, isCAN: true) == ["P0133", "P0420"])
    }

    @Test
    func noCodesMeansEmpty() {
        #expect(ELM327.parseDTCs("43 00\r", responseMode: 0x43, isCAN: true).isEmpty)
    }

    @Test
    func ignoresSearchingPrefix() {
        let bytes = ELM327.payload("SEARCHING...\r41 0D 3C\r", mode: 0x41, pid: 0x0D)
        #expect(bytes.flatMap { PID.speed.decode($0) } == 60)
    }
}
