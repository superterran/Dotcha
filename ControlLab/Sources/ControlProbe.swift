import AVFoundation
import MediaPlayer
import UIKit
import MWDATCore
import MWDATInputs
import Observation

enum TrialPair: String, CaseIterable {
    case adventurer = "Adventurer", audio = "Ray-Ban Audio", dash = "Reebok Dash", switching = "Switch pairs"
}

// Only opaque, run-local indices leave the route layer. A2DP and HFP can have
// different IDs for one frame. Never infer a physical pair from either index.
struct PortAliases {
    private var ids = [String: Int]()
    mutating func label(_ type: String, _ id: String) -> String {
        if ids[id] == nil { ids[id] = ids.count + 1 }
        return "\(type) #\(ids[id]!)"
    }
}

struct ProbeLog {
    struct Entry: Identifiable {
        let id: Int
        let text: String
    }
    private(set) var entries = [Entry]()
    private var sequence = 0
    private let origin = ContinuousClock.now
    mutating func append(_ event: String, pair: TrialPair, mode: String) {
        sequence += 1
        let elapsed = String(format: "%.2f", origin.duration(to: .now) / .seconds(1))
        entries.append(Entry(id: sequence, text: "+\(elapsed)s · \(pair.rawValue) · \(mode) · \(event)"))
        if entries.count > 400 { entries.removeFirst(entries.count - 400) }
    }
    @MainActor var report: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return (["Dotcha control lab / build \(build) / iOS \(UIDevice.current.systemVersion)",
                 "Pair labels are operator annotations. Port numbers identify routes, not frames."] +
                entries.map(\.text)).joined(separator: "\n")
    }
}

// AVAudioPlayer can synchronously activate audio even after session activation.
private actor CuePlayer {
    private var player: AVAudioPlayer?
    func stop() { player?.stop(); player = nil }

    func play() throws {
        guard let url = Bundle.main.url(forResource: "RemoteReady", withExtension: "wav") else {
            throw CocoaError(.fileNoSuchFile)
        }
        player = try AVAudioPlayer(contentsOf: url)
        player?.volume = 0.4
        guard player?.play() == true else { throw CocoaError(.fileReadUnknown) }
    }
}

@MainActor @Observable
final class ControlProbe {
    enum Mode: String { case idle = "Idle", preparing = "Preparing", media = "Media", dialing = "Starting", call = "Local call" }
    var pair: TrialPair = .adventurer {
        didSet { if oldValue != pair { clearResults(); note("Trial changed"); refresh(force: true) } }
    }
    private(set) var log = ProbeLog()
    let pairedLog = PairedLog()
    private(set) var tapCheck = TapCheck()
    private var checkTask: Task<Void, Never>?
    private var checkPlayer: TrialPlayer?
    private var muteObserver: NSObjectProtocol?
    var smart = SmartTaps()
    private var playbackCleanup: Task<Void, Never>?
    private(set) var mode = Mode.idle
    private(set) var muted = false
    private(set) var mutePending = false
    private var muteTimeout: Task<Void, Never>?
    private(set) var route = "Checking audio…"
    private(set) var inputs = [AVAudioSessionPortDescription]()
    private(set) var selection = ""
    private(set) var metaStatus = "Off"
    private(set) var listening = false
    private(set) var feedback = ""
    let glasses = ProbeGlasses()
    private let audio = AVAudioSession.sharedInstance()
    private var aliases = PortAliases()
    private var targets = [(MPRemoteCommand, Any, Bool)]()
    private var cue = CuePlayer()
    private var reference = TrialPlayer()
    private var interruptionObserver: NSObjectProtocol?
    private(set) var results = TrialResults()
    private(set) var playing = false
    private(set) var bluetooth = false
    private(set) var remaining = 0

    func clearResults() {
        results = TrialResults()
        note("Counters reset")
    }

    private func received(_ detail: String, from source: TrialResults.Source) {
        results.receive(detail, from: source)
        note("Received · " + results.last)
    }
    private var phone: ProbeCall?
    private var generation = UUID()
    var callToken: UUID { generation }
    private(set) var muteRevision = UUID()
    var sessionSummary = ""
    private var timeout: Task<Void, Never>?
    private var volumeObserver: NSKeyValueObservation?
    private var routeObserver: NSObjectProtocol?
    private var session: DeviceSession?
    private var metaTasks = [Task<Void, Never>]()
    private var listeners = [any AnyListenerToken]()
    private var metaID = UUID()
    private var requestID: UUID?
    private var lastRoute = ""
    private var mediaDeadline: ContinuousClock.Instant?

    func note(_ event: String) {
        log.append(event, pair: pair, mode: mode.rawValue)
        pairedLog.schedule { [weak self] in self?.log }
    }

    func clearLog() {
        log = ProbeLog()
        pairedLog.erase()
    }

    func logSettings() {
        note("Smart taps · \(smart.enabled ? "on" : "off") · call trigger \(smart.trigger.label(for: pair))")
    }

    private func tapObservation(_ detail: String) {
        tapCheck.observed(detail)
        note(detail)
    }

    private func endMelody() {
        checkTask?.cancel()
        checkTask = nil
        guard let player = checkPlayer else { return }
        checkPlayer = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        Task { await player.close() }
    }

    func cancelTapCheck(_ reason: String) {
        guard tapCheck.running else { return }
        tapCheck.finish(reason)
        endMelody()
        note(reason)
    }

    func checkTap() {
        guard mode == .call, smart.enabled, !tapCheck.running, !mutePending else { return }
        tapCheck.begin()
        note("In-call tap test · starting")
        let player = TrialPlayer()
        checkPlayer = player
        checkTask = Task {
            do { try await player.start() } catch {
                if checkPlayer === player { cancelTapCheck("Melody unavailable. Check the call route.") }
                return
            }
            guard checkPlayer === player else { return }
            publish(rate: 1)
            tapCheck.ready()
            if pair == .dash { tapCheck.observed("Dash double taps can hang up. Try triple left or right.") }
            note("In-call melody playing · Now Playing info published")
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            guard checkPlayer === player else { return }
            tapCheck.finish()
            endMelody()
            note("In-call test · " + tapCheck.message)
        }
    }

    func start() {
        guard routeObserver == nil else { return }
        routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification,
                                                               object: nil, queue: .main) { [weak self] n in
            let code = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            Task { @MainActor in
                self?.note("iOS route change (\(code))")
                self?.refresh()
            }
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: audio, queue: .main
        ) { [weak self] notification in
            guard let value = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  value == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in
                if self?.mode == .media { self?.stopAudio("Interrupted. Finish any call, then retry.") }
            }
        }
        volumeObserver = audio.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            guard let old = change.oldValue, let new = change.newValue, old != new else { return }
            Task { @MainActor in self?.note(new > old ? "System volume up" : "System volume down") }
        }
        muteObserver = NotificationCenter.default.addObserver(
            forName: AVAudioApplication.inputMuteStateChangeNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let value = notification.userInfo?[AVAudioApplication.muteStateKey] as? Bool else { return }
            Task { @MainActor in
                guard let self, self.mode == .call else { return }
                let event = value ? "iOS app input muted" : "iOS app input unmuted"
                if self.tapCheck.running { self.tapObservation(event) }
                else { self.note(event) }
            }
        }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--smart-taps") { smart.enabled = true }
        note("Ready")
        logSettings()
        pairedLog.setEnabled(arguments.contains("--paired-log"), log: log)
        refresh()
        if arguments.contains("--check-session") { checkSession() }
        WatchBridge.shared.start()
    }

    private func alias(_ port: AVAudioSessionPortDescription) -> String {
        aliases.label(port.portType.rawValue, port.uid)
    }

    func refresh(force: Bool = false) {
        let current = audio.currentRoute
        let available = (audio.availableInputs ?? []).filter { $0.portType == .bluetoothHFP }
        inputs = available
        route = "In: \(current.inputs.first?.portName ?? "—")\nOut: \(current.outputs.first?.portName ?? "—")"
        let hadBluetooth = bluetooth
        bluetooth = current.outputs.contains { [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType) }
        if hadBluetooth && !bluetooth { cancelTapCheck("Bluetooth output lost during tap test") }
        if hadBluetooth && !bluetooth && mode == .media {
            stopAudio("Bluetooth output lost. Select your glasses and retry.")
            return
        }
        let source = current.inputs.map(alias).joined(separator: ", ")
        let sink = current.outputs.map(alias).joined(separator: ", ")
        let options = available.map(alias).joined(separator: ", ")
        let summary = "In [\(source)] → out [\(sink)] · HFP choices [\(options)]"
        if force || summary != lastRoute {
            if summary != lastRoute { selection = "" }
            note(summary)
            lastRoute = summary
        }
    }

    func select(_ port: AVAudioSessionPortDescription?) {
        guard mode == .call else { return }
        let id = UUID()
        requestID = id
        let label = port.map(alias) ?? "system default"
        note("Requested \(label)")
        do {
            try audio.setPreferredInput(port)
            selection = "Checking audio route…"
            Task {
                try? await Task.sleep(for: .seconds(2))
                guard requestID == id, mode == .call else { return }
                refresh()
                if let port {
                    let route = audio.currentRoute
                    let matched = route.inputs.contains { $0.uid == port.uid } &&
                        route.outputs.contains { $0.portType == .bluetoothHFP }
                    selection = matched ? "Requested mic active with Bluetooth output" : "Requested route not confirmed"
                } else { selection = "Preference cleared" }
                note(selection)
            }
        } catch { selection = "Route request failed"; note(selection) }
    }

    private func listenForCommands() {
        let center = MPRemoteCommandCenter.shared()
        let events: [(MPRemoteCommand, PlayerCommand)] = [(center.playCommand, .play), (center.pauseCommand, .pause),
                      (center.togglePlayPauseCommand, .toggle), (center.stopCommand, .stop),
                      (center.nextTrackCommand, .next), (center.previousTrackCommand, .previous)]
        let id = generation
        for (command, action) in events {
            let old = command.isEnabled
            command.isEnabled = true
            let token = command.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in
                    guard let self, self.generation == id else { return }
                    if let limit = self.mediaDeadline, ContinuousClock.now >= limit {
                        self.stopAudio("Media test expired")
                        return
                    }
                    guard self.mode == .media || self.mode == .call else { return }
                    self.received(action.rawValue, from: .player)
                    await self.routeCommand(action, source: "Media · " + action.rawValue)
                }
                return .success
            }
            targets.append((command, token, old))
        }
    }

    private func routeCommand(_ command: PlayerCommand, source: String) async {
        let foreground = UIApplication.shared.applicationState == .active
        switch smart.action(for: command, mode: mode, foreground: foreground) {
        case .observe:
            let reason = !smart.enabled ? "Smart taps is off" :
                (!foreground ? "Lab is not active" : "No mute mapping for this command")
            tapObservation(source + " · " + reason)
        case .playback(let action):
            if command == smart.callCommand && !foreground { note("Local call skipped · lab is not active") }
            if action == .stop { stopAudio("Received Stop"); return }
            await control(action)
        case .mute:
            guard !mutePending, smart.acceptMute() else {
                tapObservation(source + (mutePending ? " · mute already requested" : " · duplicate suppressed"))
                return
            }
            requestMute(source: source)
        case .localCall:
            stopAudio("Smart taps · \(source) → local call")
            await call(fromMedia: true)
        }
    }

    func control(_ command: PlayerCommand) async {
        guard mode == .media else { return }
        let id = generation
        let active = await reference.perform(command)
        guard generation == id else { return }
        playing = active
        publish(rate: active ? 1 : 0)
    }

    func checkOutput() async {
        guard mode == .call else { return }
        let id = generation
        do {
            try await cue.play()
            guard generation == id else { return }
            note("Screen · played output cue")
        } catch {
            guard generation == id else { return }
            note("Could not play output cue")
        }
        refresh(force: true)
    }

    private var playbackActive = false
    private func releasePlayback() async {
        guard playbackActive else { return }
        playbackActive = false
        if #available(iOS 27, *) {
            _ = try? await audio.deactivate(options: [.notifyOthersOnDeactivation])
        } else {
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func media() async {
        guard mode == .idle else { return }
        feedback = ""
        mode = .preparing
        let id = generation
        await playbackCleanup?.value
        guard generation == id else { return }
        do {
            try audio.setCategory(.playback, mode: .default)
            if #available(iOS 27, *) {
                guard try await audio.activate(options: []) else { throw CocoaError(.fileReadUnknown) }
            } else {
                try audio.setActive(true)
            }
            playbackActive = true
            guard id == generation else {
                if mode == .idle { await releasePlayback() }
                return
            }
            refresh(force: true)
            try await reference.start()
            guard id == generation else { return }
            let deadline = ContinuousClock.now + .seconds(30)
            mediaDeadline = deadline
            remaining = 30
            mode = .media
            playing = true
            clearResults()
            listenForCommands()
            publish(rate: 1)
            note("30-second audio test started")
            timeout = Task {
                while id == generation {
                    let seconds = deadline - ContinuousClock.now
                    if seconds <= .zero {
                        stopAudio(results.media == 0 ? "No media commands received. Check the output and try Control Center." :
                                  "Media test finished")
                        return
                    }
                    remaining = Int(ceil(seconds / .seconds(1)))
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
            }
        } catch {
            if generation == id { stopAudio("Audio unavailable. End other calls or playback, then retry.") }
        }
    }

    private func publish(rate: Double) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "Dotcha · Control test",
            MPNowPlayingInfoPropertyPlaybackRate: rate
        ]
    }

    func call(fromMedia: Bool = false) async {
        guard mode == .idle else { return }
        if !fromMedia { clearResults() }
        mode = .dialing
        tapCheck = TapCheck()
        logSettings()
        feedback = ""
        let id = generation
        await playbackCleanup?.value
        guard generation == id else { return }
        let allowed = await AVAudioApplication.requestRecordPermission()
        guard generation == id else { return }
        guard allowed else { stopAudio("Allow microphone access in Settings for the local call test"); return }
        let local = ProbeCall()
        phone = local
        listenForCommands()
        local.onEnd = { [weak self] reason in
            guard let self, self.generation == id else { return }
            if reason == nil { self.received("End call", from: .call) }
            self.stopAudio(reason.map { "CallKit · " + $0 } ?? "CallKit ended the call")
        }
        local.onMute = { [weak self] value in
            guard let self, self.generation == id else { return }
            self.muteTimeout?.cancel()
            self.mutePending = false
            self.tapCheck.confirmed(value)
            self.endMelody()
            self.smart.confirmedMute()
            self.muteRevision = UUID()
            self.muted = value
            self.received(value ? "Mute" : "Unmute", from: .call)
        }
        do {
            try await local.activate()
            guard id == generation else { return }
            local.connected()
            mode = .call
            note("CallKit connected")
            refresh()
            timeout = Task {
                do { try await Task.sleep(for: .seconds(120)) } catch { return }
                if generation == id { stopAudio("Time limit reached") }
            }
        } catch { if id == generation { stopAudio("CallKit could not start") } }
    }

    func requestMute(source: String = "Screen") {
        guard mode == .call, !mutePending, let phone else { return }
        mutePending = true
        tapCheck.requested(source, muted: !muted)
        endMelody()
        note(source + (muted ? " · unmute requested" : " · mute requested"))
        let id = generation
        muteTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            guard let self, self.generation == id, self.mutePending else { return }
            self.stopAudio("CallKit did not confirm mute. Local test stopped.")
        }
        phone.requestMute(!muted)
    }

    func stopAudio(_ message: String = "") {
        if mode != .idle { note(message.isEmpty ? "Stopped" : message) }
        cancelTapCheck("Tap test stopped with audio")
        feedback = message
        generation = UUID()
        muteRevision = UUID()
        mediaDeadline = nil
        timeout?.cancel()
        timeout = nil
        for (command, token, old) in targets {
            command.removeTarget(token)
            command.isEnabled = old
        }
        targets.removeAll()
        playing = false
        remaining = 0
        if mode == .media { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
        let oldTrack = reference
        reference = TrialPlayer()
        let stopped = generation
        let priorCleanup = playbackCleanup
        playbackCleanup = Task {
            await priorCleanup?.value
            await oldTrack.close()
            if generation == stopped { await releasePlayback() }
        }
        let previous = cue
        cue = CuePlayer()
        Task { await previous.stop() }
        phone?.finish(failed: mode == .dialing)
        phone = nil
        muteTimeout?.cancel()
        muteTimeout = nil
        mutePending = false
        muted = false
        mode = .idle
        selection = ""
        requestID = nil
        refresh()
    }

    var hardware: String {
        guard glasses.registered else { return "Registration needed" }
        guard glasses.glassesLinked == true else { return "No supported link" }
        return "Wear: \(glasses.wear) · Hinge: \(glasses.hinge)"
    }

    func startInputs(_ source: InputSource) {
        guard pair == .adventurer, !listening, let device = glasses.glassesID, glasses.glassesLinked == true else { return }
        clearResults()
        let id = metaID
        let name = String(describing: source)
        listening = true
        metaStatus = "Starting \(name)"
        note(metaStatus)
        do {
            let next = try Wearables.shared.createSession(deviceSelector: SpecificDeviceSelector(device: device))
            session = next
            let states = next.stateStream()
            let errors = next.errorStream()
            metaTasks.append(Task { [weak self] in
                for await _ in errors {
                    guard let self, self.metaID == id else { return }
                    self.stopInputs("Device session error")
                    return
                }
            })
            metaTasks.append(Task { [weak self] in
                for await state in states {
                    guard let self, self.metaID == id else { return }
                    self.note("Meta session · \(state)")
                    switch state {
                    case .started:
                        self.attach(next, source: source, id: id)
                    case .paused, .stopped:
                        self.stopInputs("Session \(state)")
                    default: break
                    }
                }
            })
            try next.start()
            metaTasks.append(Task { [weak self] in
                do { try await Task.sleep(for: .seconds(120)) } catch { return }
                if self?.metaID == id { self?.stopInputs("Input test expired") }
            })
        } catch { stopInputs("Could not start device session") }
    }

    private func attach(_ session: DeviceSession, source: InputSource, id: UUID) {
        guard session.deviceId == glasses.glassesID, glasses.glassesLinked else {
            stopInputs("Active device changed")
            return
        }
        let config = InputsConfiguration(sources: [source], consumeBack: false)
        guard let input = try? session.addInputs(configuration: config) else {
            stopInputs("Input unavailable")
            return
        }
        let label = String(describing: source)
        listeners.append(input.statePublisher.listen { [weak self] state in
            Task { @MainActor in
                guard let self, self.metaID == id else { return }
                self.metaStatus = "\(label) · \(state)"
                self.note(self.metaStatus)
            }
        })
        listeners.append(input.errorPublisher.listen { [weak self] _ in
            Task { @MainActor in
                guard let self, self.metaID == id else { return }
                self.stopInputs("Input error")
            }
        })
        metaStatus = "\(label) · \(input.state)"
        note(metaStatus)
        metaTasks.append(Task { [weak self] in
            for await event in input.events {
                guard let self, self.metaID == id, self.glasses.glassesID == session.deviceId else { return }
                self.received(Self.describe(event), from: .meta)
                if self.mode == .call {
                    if case .select = event, event.source == .captouch {
                        await self.routeCommand(.toggle, source: "Touchpad · Select")
                    } else if case .button(.action, .actionButton, _) = event {
                        await self.routeCommand(.toggle, source: "Meta · Action button")
                    } else if self.tapCheck.running {
                        self.tapCheck.observed(Self.describe(event) + " · no mute mapping")
                    }
                }
            }
            if self?.metaID == id { self?.stopInputs("Input stream ended") }
        })
    }

    static func describe(_ event: InputEvent) -> String {
        let detail: String
        switch event {
        case .capture(let press, _, _): detail = "\(press)"
        case .button(let button, _, _): detail = "\(button)"
        case .nav(let direction, _, _): detail = "\(direction)"
        case .select: detail = "Select"
        case .back: detail = "Back"
        case .drag(let action, _, _, _, _, _, _): detail = "Drag \(action)"
        @unknown default: detail = "Other input"
        }
        return "\(event.source) · \(detail)"
    }

    func stopInputs(_ reason: String = "Off") {
        metaID = UUID()
        for task in metaTasks { task.cancel() }
        metaTasks.removeAll()
        let old = listeners
        listeners.removeAll()
        Task { for token in old { await token.cancel() } }
        session?.stop()
        session = nil
        if listening { note("Meta · \(reason)") }
        listening = false
        metaStatus = reason
    }
}
