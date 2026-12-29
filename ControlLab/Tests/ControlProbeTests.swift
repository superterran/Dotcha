import XCTest
import AVFoundation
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
            XCTAssertEqual(line, "captureButton · \(press)")
        }
        XCTAssertEqual(ControlProbe.describe(.select(source: .captouch, timestampMs: 11)), "captouch · Select")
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

    func testAnnotationAndVolumeAreNotCommands() {
        let probe = ControlProbe()
        probe.note("Trying · Single tap")
        probe.note("System volume up")
        XCTAssertEqual(probe.results.total, 0)
        var results = TrialResults()
        results.receive("Next", from: .player)
        results.receive("Select", from: .meta)
        results.receive("Mute", from: .call)
        XCTAssertEqual(results.media, 1)
        XCTAssertEqual(results.inputs, 1)
        XCTAssertEqual(results.calls, 1)
        XCTAssertEqual(results.last, "CallKit · Mute")
    }

    func testTrackIsAudibleAndTwoRegistersDiffer() throws {
        let low = TrialTrack.wave(high: false)
        let high = TrialTrack.wave(high: true)
        XCTAssertNotEqual(low, high)
        XCTAssertTrue(low.dropFirst(44).contains { $0 != 0 })
        for wave in [low, high] {
            let player = try AVAudioPlayer(data: wave)
            XCTAssertEqual(player.duration, 4, accuracy: 0.01)
        }
    }

    func testGuideCoversGesturesAndSeparatesMuteFromHangup() {
        let media = Set(GuidePage.media.steps.map(\.title))
        let call = Set(GuidePage.call.steps.map(\.title))
        for name in ["Single tap", "Double tap", "Triple tap", "Long touch", "Swipe forward", "Swipe back"] {
            XCTAssertTrue(media.contains(name) && call.contains(name))
        }
        XCTAssertEqual(GuidePage.call.steps.last?.title, "Double tap")
        XCTAssertTrue(GuidePage.call.steps.first?.instructions.contains("CallKit · Mute") == true)
        for page in GuidePage.allCases {
            XCTAssertEqual(Set(page.steps.map(\.id)).count, page.steps.count)
        }
    }

    func testCallShortcutIsOptInAndScopedToActiveMedia() {
        var taps = SmartTaps()
        XCTAssertEqual(taps.action(for: .previous, mode: .media, foreground: true), .playback(.previous))
        XCTAssertEqual(taps.action(for: .toggle, mode: .call, foreground: true), .observe)
        taps.enabled = true
        XCTAssertEqual(taps.action(for: .previous, mode: .media, foreground: true), .localCall)
        XCTAssertEqual(taps.action(for: .previous, mode: .media, foreground: false), .playback(.previous))
        XCTAssertEqual(taps.action(for: .next, mode: .media, foreground: true), .playback(.next))
        for mode in [ControlProbe.Mode.idle, .dialing, .preparing, .call] {
            XCTAssertEqual(taps.action(for: .previous, mode: mode, foreground: true), .observe)
        }
        taps.trigger = .double
        XCTAssertEqual(taps.action(for: .next, mode: .media, foreground: true), .localCall)
        XCTAssertEqual(taps.action(for: .previous, mode: .media, foreground: true), .playback(.previous))
        taps.trigger = .off
        XCTAssertEqual(taps.action(for: .next, mode: .media, foreground: true), .playback(.next))
    }

    func testSingleTapChangesWithContextAndOverlapsAreSuppressed() {
        var taps = SmartTaps()
        taps.enabled = true
        for command in [PlayerCommand.play, .pause, .toggle] {
            XCTAssertEqual(taps.action(for: command, mode: .call, foreground: true), .mute)
            XCTAssertEqual(taps.action(for: command, mode: .call, foreground: false), .observe)
            XCTAssertEqual(taps.action(for: command, mode: .media, foreground: true), .playback(command))
        }
        XCTAssertEqual(taps.action(for: .stop, mode: .call, foreground: true), .observe)
        let start = ContinuousClock.now
        XCTAssertTrue(taps.acceptMute(now: start))
        XCTAssertFalse(taps.acceptMute(now: start + .milliseconds(250)))
        XCTAssertTrue(taps.acceptMute(now: start + .seconds(2)))
    }

    func testGuideTracksSelectedCallGesture() throws {
        var taps = SmartTaps()
        taps.enabled = true
        for trigger in [SmartTaps.Trigger.double, .triple] {
            taps.trigger = trigger
            let step = try XCTUnwrap(GuidePage.media.steps.first { $0.title == trigger.rawValue })
            XCTAssertTrue(GuidePage.media.instructions(step, taps).contains("starts a local test call"))
            taps.enabled = false
            XCTAssertTrue(GuidePage.media.instructions(step, taps).contains("pitch"))
            taps.enabled = true
        }
    }

    func testTapCheckSeparatesNoSignalFromUnmappedCommandsAndConfirmation() {
        var check = TapCheck()
        check.begin()
        check.ready()
        check.finish()
        XCTAssertTrue(check.message.contains("No command"))
        check.begin()
        check.observed("Previous · no mute mapping")
        check.finish()
        XCTAssertTrue(check.message.contains("no mute mapping"))
        check.begin()
        check.requested("Media · Pause", muted: true)
        XCTAssertFalse(check.running)
        XCTAssertTrue(check.message.contains("requested"))
        check.finish()
        check.confirmed(true)
        XCTAssertEqual(check.message, "Media · Pause → CallKit · Mute")
        check.confirmed(false)
        XCTAssertEqual(check.message, "CallKit · Unmute")
    }

    func testPairedLogIsOptInBoundedAndErasable() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = PairedLog(directory: directory)
        let path = directory.appendingPathComponent("ControlLab-events.log")
        var log = ProbeLog()
        log.append("first event", pair: .audio, mode: "Idle")
        cache.write(log)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path.path))
        cache.setEnabled(true, log: log)
        XCTAssertEqual(try String(contentsOf: path, encoding: .utf8), log.report)
        for i in 1...400 { log.append("event \(i)", pair: .audio, mode: "Media") }
        let updated = log
        cache.schedule { updated }
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(try String(contentsOf: path, encoding: .utf8), updated.report)
        XCTAssertFalse(updated.report.contains("first event"))
        cache.schedule { updated }
        cache.setEnabled(false, log: updated)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(FileManager.default.fileExists(atPath: path.path))
    }

    func testTapCheckCannotArmWithoutLocalCall() {
        let probe = ControlProbe()
        probe.smart.enabled = true
        probe.checkTap()
        XCTAssertFalse(probe.tapCheck.running)
        XCTAssertEqual(probe.results.total, 0)
    }

    func testOnlyTheCurrentWatchButtonCanChangeMute() async throws {
        let id = UUID()
        let first = MuteStatus.live(muted: false, revision: id)
        let command = try XCTUnwrap(first.nextRequest)
        XCTAssertEqual(command, .setMuted(true, revision: id))
        XCTAssertEqual(try JSONDecoder().decode(MuteRequest.self, from: JSONEncoder().encode(command)), command)
        XCTAssertNotEqual(command, MuteStatus.live(muted: true, revision: UUID()).nextRequest)
        XCTAssertNotEqual(command, MuteStatus.live(muted: false, revision: UUID()).nextRequest)
        for status in [MuteStatus.unavailable, .waiting, .rejected, .noLabCall] {
            XCTAssertNil(status.nextRequest)
        }
        let probe = ControlProbe()
        let result = await probe.handle(command, source: "Watch")
        XCTAssertEqual(result, .noLabCall)
        XCTAssertFalse(probe.mutePending)
        XCTAssertEqual(probe.mode, .idle)
    }

    func testLiveCheckDoesNotStartAudioOrClaimMute() {
        let probe = ControlProbe()
        probe.checkSession()
        XCTAssertTrue(probe.sessionSummary.contains("CallKit"))
        XCTAssertEqual(probe.mode, .idle)
        XCTAssertEqual(probe.results.total, 0)
        XCTAssertEqual(probe.remoteStatus, .noLabCall)
        XCTAssertFalse(probe.playing)
        XCTAssertFalse(probe.listening)
    }

    func testDashUsesLeftAndRightGesturesWithoutMetaRegistration() throws {
        let probe = ControlProbe()
        probe.pair = .dash
        probe.startInputs(.captouch)
        XCTAssertFalse(probe.listening)
        probe.smart.enabled = true
        for (trigger, name, command) in [(SmartTaps.Trigger.triple, "Triple left", PlayerCommand.previous),
                                         (.double, "Triple right", .next)] {
            probe.smart.trigger = trigger
            XCTAssertEqual(trigger.label(for: .dash), name)
            XCTAssertEqual(probe.smart.action(for: command, mode: .media, foreground: true), .localCall)
            let steps = GuidePage.media.steps(for: .dash, smart: probe.smart)
            XCTAssertTrue(try XCTUnwrap(steps.first { $0.title == name }).instructions.contains("local test call"))
        }
        XCTAssertTrue(GuidePage.call.steps(for: .dash, smart: probe.smart).last?.instructions.contains("end a call") == true)
    }
}
