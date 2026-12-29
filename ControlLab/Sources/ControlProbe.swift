import AVFoundation
import MediaPlayer
import MWDATCore
import MWDATInputs
import Observation

enum TrialPair: String, CaseIterable {
    case adventurer = "Adventurer", audio = "Ray-Ban Audio", switching = "Switch pairs"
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
        didSet { if oldValue != pair { note("Trial changed"); refresh(force: true) } }
    }
    var log = ProbeLog()
    private(set) var mode = Mode.idle
    private(set) var muted = false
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
    private var phone: ProbeCall?
    private var generation = UUID()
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

    func note(_ event: String) { log.append(event, pair: pair, mode: mode.rawValue) }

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
        volumeObserver = audio.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            guard let old = change.oldValue, let new = change.newValue, old != new else { return }
            Task { @MainActor in self?.note(new > old ? "System volume up" : "System volume down") }
        }
        note("Ready")
        refresh()
    }

    private func alias(_ port: AVAudioSessionPortDescription) -> String {
        aliases.label(port.portType.rawValue, port.uid)
    }

    func refresh(force: Bool = false) {
        let current = audio.currentRoute
        let available = (audio.availableInputs ?? []).filter { $0.portType == .bluetoothHFP }
        inputs = available
        route = "In: \(current.inputs.first?.portName ?? "—")\nOut: \(current.outputs.first?.portName ?? "—")"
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
        let events = [(center.playCommand, "Play"), (center.pauseCommand, "Pause"),
                      (center.togglePlayPauseCommand, "Play/pause"), (center.stopCommand, "Stop"),
                      (center.nextTrackCommand, "Next"), (center.previousTrackCommand, "Previous")]
        let id = generation
        for (command, label) in events {
            let old = command.isEnabled
            command.isEnabled = true
            let token = command.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in
                    guard let self, self.generation == id else { return }
                    if let limit = self.mediaDeadline, ContinuousClock.now >= limit {
                        self.stopAudio("Media test expired")
                        return
                    }
                    self.note("Media · \(label)")
                }
                return .success
            }
            targets.append((command, token, old))
        }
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
    private func releasePlayback() {
        guard playbackActive else { return }
        playbackActive = false
        if #available(iOS 27, *) {
            audio.deactivate(options: [.notifyOthersOnDeactivation]) { _, _ in }
        } else {
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func media() async {
        guard mode == .idle else { return }
        feedback = ""
        mode = .preparing
        let id = generation
        do {
            try audio.setCategory(.playback, mode: .default)
            if #available(iOS 27, *) {
                guard try await audio.activate(options: []) else { throw CocoaError(.fileReadUnknown) }
            } else {
                try audio.setActive(true)
            }
            playbackActive = true
            guard id == generation else {
                if mode == .idle { releasePlayback() }
                return
            }
            mediaDeadline = .now + .seconds(121)
            mode = .media
            try await cue.play()
            guard id == generation else { return }
            listenForCommands()
            publish(rate: 1)
            note("Ready cue")
            refresh()
            timeout = Task {
                do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
                guard id == generation else { return }
                await cue.stop()
                guard id == generation else { return }
                publish(rate: 0)
                releasePlayback()
                note("Standby · try gestures")
                do { try await Task.sleep(for: .seconds(120)) } catch { return }
                if generation == id { stopAudio() }
            }
        } catch { if generation == id { stopAudio("Could not start media test") } }
    }

    private func publish(rate: Double) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "Dotcha · Control test",
            MPNowPlayingInfoPropertyPlaybackRate: rate
        ]
    }

    func call() async {
        guard mode == .idle else { return }
        mode = .dialing
        feedback = ""
        let id = generation
        let allowed = await AVAudioApplication.requestRecordPermission()
        guard generation == id else { return }
        guard allowed else { stopAudio("Allow microphone access in Settings for the local call test"); return }
        let local = ProbeCall()
        phone = local
        listenForCommands()
        local.onEnd = { [weak self] reason in
            guard let self, self.generation == id else { return }
            self.stopAudio(reason == nil ? "CallKit ended the call" : "CallKit interrupted the test")
        }
        local.onMute = { [weak self] value in
            guard let self, self.generation == id else { return }
            self.muted = value
            self.note(value ? "CallKit · mute" : "CallKit · unmute")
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

    func requestMute() {
        guard mode == .call else { return }
        note(muted ? "Screen · unmute requested" : "Screen · mute requested")
        phone?.requestMute(!muted)
    }

    func stopAudio(_ message: String = "") {
        if mode != .idle { note(message.isEmpty ? "Stopped" : message) }
        feedback = message
        generation = UUID()
        mediaDeadline = nil
        timeout?.cancel()
        timeout = nil
        for (command, token, old) in targets {
            command.removeTarget(token)
            command.isEnabled = old
        }
        targets.removeAll()
        if mode == .media {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            releasePlayback()
        }
        let previous = cue
        cue = CuePlayer()
        Task { await previous.stop() }
        phone?.finish(failed: mode == .dialing)
        phone = nil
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
        guard !listening, let device = glasses.glassesID, glasses.glassesLinked == true else { return }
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
        listeners.append(input.errorPublisher.listen { [weak self] error in
            Task { @MainActor in
                guard let self, self.metaID == id else { return }
                self.stopInputs("Input error · \(error.description)")
            }
        })
        metaStatus = "\(label) · \(input.state)"
        note(metaStatus)
        metaTasks.append(Task { [weak self] in
            for await event in input.events {
                guard let self, self.metaID == id, self.glasses.glassesID == session.deviceId else { return }
                self.note(Self.describe(event))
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
        return "Meta · \(event.source) · \(detail)"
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
