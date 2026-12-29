import XCTest
import MWDATInputs
@testable import ControlLab

@MainActor final class ControlProbeTests: XCTestCase {
    func testRouteAliasesAreStableAndRedacted() {
        var aliases = PortAliases()
        let first = aliases.label("HFP", "private:one")
        let second = aliases.label("HFP", "private:two")
        XCTAssertEqual(first, aliases.label("HFP", "private:one"))
        XCTAssertNotEqual(first, second)
        var log = ProbeLog()
        log.append(first, pair: .audio, mode: "Local call")
        XCTAssertFalse(log.report.contains("private"))
        XCTAssertTrue(log.report.contains("Ray-Ban Audio · Local call · HFP #1"))
    }

    func testBoundedHistoryKeepsTrialContext() {
        var log = ProbeLog()
        for i in 0...400 { log.append("event \(i)", pair: .switching, mode: "Media") }
        XCTAssertEqual(log.entries.count, 400)
        XCTAssertEqual(log.entries.first?.id, 2)
        XCTAssertTrue(log.report.hasSuffix("Switch pairs · Media · event 400"))
    }

    func testPhysicalEventsPreservePressTypeWithoutDeviceTimestamps() {
        for press in [CapturePressType.shortPress, .doublePress, .hold] {
            let line = ControlProbe.describe(.capture(press, source: .captureButton, timestampMs: 1234567))
            XCTAssertEqual(line, "Meta · captureButton · \(press)")
        }
        XCTAssertEqual(ControlProbe.describe(.select(source: .captouch, timestampMs: 11)), "Meta · captouch · Select")
    }

    func testUnavailableHardwareDoesNotOpenASession() {
        let probe = ControlProbe()
        probe.pair = .audio
        probe.startInputs(.captureButton)
        XCTAssertFalse(probe.listening)
        probe.requestMute()
        XCTAssertFalse(probe.muted)
        probe.stopInputs()
        probe.stopAudio()
        XCTAssertEqual(probe.mode, .idle)
    }
}
