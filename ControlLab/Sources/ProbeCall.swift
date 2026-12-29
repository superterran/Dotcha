import AVFoundation
import CallKit

// Local CallKit lifecycle only. There is no audio tap, recorder, peer or transport.
@MainActor final class ProbeCall: NSObject, @preconcurrency CXProviderDelegate {
    private let id = UUID()
    private let provider: CXProvider
    private let controller = CXCallController(queue: .main)
    private var ready = false
    private var active = false
    private var started = false
    private var ended = false
    private var rejected = false
    var onMute: ((Bool) -> Void)?
    var onEnd: ((String?) -> Void)?

    override init() {
        let configuration = CXProviderConfiguration()
        configuration.supportedHandleTypes = [.generic]
        configuration.includesCallsInRecents = false
        configuration.maximumCallsPerCallGroup = 1
        configuration.maximumCallGroups = 1
        configuration.supportsVideo = false
        provider = CXProvider(configuration: configuration)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    func activate() async throws {
        let limit = ContinuousClock.now + .seconds(15)
        var submitted = false
        while !active || !started {
            guard !ended, !rejected, ContinuousClock.now < limit else { throw CancellationError() }
            if ready && !submitted {
                submitted = true
                submitStart()
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    // Keep the timeout running even if the system transaction stalls.
    private func submitStart() {
        let handle = CXHandle(type: .generic, value: "Dotcha Lab · Local test")
        controller.request(CXTransaction(action: CXStartCallAction(call: id, handle: handle))) { [weak self] error in
            if error != nil { Task { @MainActor in self?.rejected = true } }
        }
    }

    func connected() { provider.reportOutgoingCall(with: id, connectedAt: Date()) }

    func requestMute(_ value: Bool) {
        guard !ended, started else { return }
        controller.request(CXTransaction(action: CXSetMutedCallAction(call: id, muted: value))) { [weak self] error in
            if error != nil { Task { @MainActor in self?.onEnd?("Mute rejected") } }
        }
    }

    func finish(failed: Bool) {
        guard !ended else { return }
        ended = true
        onEnd = nil
        onMute = nil
        if started {
            provider.reportCall(with: id, endedAt: Date(), reason: failed ? .failed : .remoteEnded)
        }
        provider.invalidate()
    }

    func providerDidBegin(_ provider: CXProvider) { ready = true }
    func providerDidReset(_ provider: CXProvider) {
        started = false
        ended = true
        onEnd?("Reset")
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        guard !ended, action.callUUID == id else { action.fail(); return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat,
                                                             options: [.allowBluetoothHFP, .defaultToSpeaker])
            started = true
            action.fulfill()
            provider.reportOutgoingCall(with: id, startedConnectingAt: Date())
        } catch { rejected = true; action.fail() }
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) { active = true }
    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        active = false
        if !ended { onEnd?("Interrupted") }
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        guard !ended, action.callUUID == id else { action.fail(); return }
        onMute?(action.isMuted)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard !ended, action.callUUID == id else { action.fail(); return }
        started = false
        action.fulfill()
        onEnd?(nil)
    }
}
