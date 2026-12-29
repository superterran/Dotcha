import AppIntents
import AVFAudio
import CallKit
import WatchConnectivity

extension ControlProbe {
    static let shared = ControlProbe()

    var remoteStatus: MuteStatus {
        guard mode == .call else { return .noLabCall }
        return mutePending ? .waiting : .live(muted: muted, revision: muteRevision)
    }

    func handle(_ command: MuteRequest, source: String) async -> MuteStatus {
        if command == .status { return remoteStatus }
        guard case let .setMuted(value, _) = command, command == remoteStatus.nextRequest else {
            note(source + " · skipped stale or unavailable control")
            return mode == .call ? .rejected : .noLabCall
        }
        let id = callToken
        requestMute(source: source)
        for _ in 0..<55 {
            guard !Task.isCancelled, id == callToken, mode == .call else { return .rejected }
            if !mutePending { return muted == value ? remoteStatus : .rejected }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return .rejected
    }

    func checkSession() {
        guard mode == .idle else {
            sessionSummary = "Stop the lab test before checking another session."
            return
        }
        // One snapshot. Never collect call identifiers, participants or history.
        let connected = CXCallObserver().calls.contains { $0.hasConnected && !$0.hasEnded }
        let otherAudio = AVAudioSession.sharedInstance().isOtherAudioPlaying
        let status = connected ? "Connected call visible in CallKit" : "No connected call visible in CallKit"
        sessionSummary = status + (otherAudio ? " · other audio detected" : " · no other audio reported")
        note("Session check · " + sessionSummary + " · no lab call to mute")
        pairedLog.write(log)
    }
}

struct ToggleLabMute: AppIntent {
    static let title: LocalizedStringResource = "Toggle Lab Mute"
    static let description = IntentDescription("Toggle the microphone for an active Dotcha Lab call only.")
    static let supportedModes: IntentModes = [.background]
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let probe = ControlProbe.shared
        guard let command = probe.remoteStatus.nextRequest else {
            if probe.mode == .idle { probe.checkSession() }
            return .result(dialog: "No available lab call. Other apps are unchanged.")
        }
        let result = await probe.handle(command, source: "Shortcut")
        if case .live(let muted, _) = result {
            if muted { return .result(dialog: "Lab call muted.") }
            return .result(dialog: "Lab call unmuted.")
        }
        return .result(dialog: "Mute change unconfirmed. Check Dotcha Lab.")
    }
}

struct LabShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ToggleLabMute(), phrases: ["Toggle mute in \(.applicationName)"],
                    shortTitle: "Toggle Lab Mute", systemImageName: "mic.slash")
    }
}

// WCSession delivers reply closures on a private serial queue. Move each
// callback to the main actor once, without sharing mutable data.
private struct WatchReply: @unchecked Sendable {
    let send: (Data) -> Void
}

final class WatchBridge: NSObject, WCSessionDelegate {
    @MainActor static let shared = WatchBridge()
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        let availability = !session.isPaired ? "No paired Watch" :
            (session.isWatchAppInstalled ? "Watch app installed" : "Watch app not installed")
        Task { @MainActor in
            let probe = ControlProbe.shared
            probe.note(availability)
            probe.pairedLog.write(probe.log)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func session(_ session: WCSession, didReceiveMessageData data: Data,
                 replyHandler: @escaping (Data) -> Void) {
        let reply = WatchReply(send: replyHandler)
        Task { @MainActor in
            guard let command = try? JSONDecoder().decode(MuteRequest.self, from: data) else {
                reply.send(Data())
                return
            }
            let status = await ControlProbe.shared.handle(command, source: "Watch")
            reply.send((try? JSONEncoder().encode(status)) ?? Data())
        }
    }
}
