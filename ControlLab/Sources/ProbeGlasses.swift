import Foundation
import MWDATCore
import Observation

// Keep the ordinary Bluetooth tests independent of registration and sensor access.
@MainActor @Observable
final class ProbeGlasses {
    private(set) var registered = false
    private(set) var registering = false
    private(set) var issue: String?
    private(set) var deviceName: String?
    private(set) var glassesID: String?
    private(set) var glassesLinked = false
    private(set) var wear = DonState.unknown
    private(set) var hinge = HingeState.unknown
    private var selector: AutoDeviceSelector?
    private var listener: (any AnyListenerToken)?

    func register() async {
        guard !registering else { return }
        issue = nil
        if selector == nil {
            do { try Wearables.configure() }
            catch { issue = "Could not configure Meta. Check the signing team and Developer Mode."; return }
            let api = Wearables.shared
            let devices = AutoDeviceSelector(wearables: api)
            selector = devices
            registered = api.registrationState == .registered
            update()
            Task { [weak self] in
                for await state in api.registrationStateStream() {
                    guard let self else { return }
                    registered = state == .registered
                    if registered { registering = false; issue = nil }
                    update()
                }
            }
            Task { [weak self] in
                for await _ in devices.activeDeviceStream() {
                    guard let self else { return }
                    update()
                }
            }
        }
        guard !registered else { return }
        registering = true
        defer { registering = false }
        do { try await Wearables.shared.startRegistration() }
        catch {
            if case .alreadyRegistered = error { registered = true; update() }
            else { issue = "Check Meta AI, the active glasses and Developer Mode, then retry." }
        }
    }

    func open(_ url: URL) async {
        guard selector != nil, url.scheme == "dotchalab" else { return }
        do { _ = try await Wearables.shared.handleUrl(url) }
        catch { issue = "Could not finish registration. Retry in Meta AI." }
    }

    private func update() {
        let id = registered ? selector?.activeDevice : nil
        guard id != glassesID || listener == nil else { return }
        if let listener { Task { await listener.cancel() } }
        listener = nil
        glassesID = id
        deviceName = nil
        glassesLinked = false
        hinge = .unknown
        wear = .unknown
        guard let id, let device = Wearables.shared.deviceForIdentifier(id) else { return }
        deviceName = device.name
        glassesLinked = device.linkState == .connected
        wear = device.donState
        hinge = device.hingeState
        listener = device.addDeviceStateListener { [weak self] state in
            Task { @MainActor in
                guard let self, self.glassesID == id else { return }
                self.glassesLinked = state.linkState == .connected
                self.wear = state.donState
                self.hinge = state.hingeState
            }
        }
    }
}
