import SwiftUI
import WatchConnectivity
import WatchKit

@MainActor final class MuteRemote: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var status = MuteStatus.unavailable
    @Published private(set) var changing = false
    private var pending: UUID?
    private var timeout: Task<Void, Never>?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.send(.status) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.send(.status) }
    }

    func invalidate() {
        timeout?.cancel()
        pending = nil
        changing = false
        status = .unavailable
    }

    func send(_ command: MuteRequest) {
        guard pending == nil else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable,
              let data = try? JSONEncoder().encode(command) else { invalidate(); return }
        let id = UUID()
        pending = id
        changing = command != .status
        if changing { status = .waiting }
        timeout = Task {
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            finish(.unavailable, id: id, command: command)
        }
        session.sendMessageData(data) { reply in
            let result = (try? JSONDecoder().decode(MuteStatus.self, from: reply)) ?? .unavailable
            Task { @MainActor in self.finish(result, id: id, command: command) }
        } errorHandler: { _ in
            Task { @MainActor in self.finish(.unavailable, id: id, command: command) }
        }
    }

    private func finish(_ result: MuteStatus, id: UUID, command: MuteRequest) {
        guard pending == id else { return }
        timeout?.cancel()
        pending = nil
        changing = false
        status = result
        if case .setMuted(let target, _) = command {
            if case .live(let muted, _) = result, muted == target {
                WKInterfaceDevice.current().play(.success)
            } else { WKInterfaceDevice.current().play(.failure) }
        }
    }
}

@main struct LabWatch: App {
    @StateObject private var remote = MuteRemote()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 5) {
                Text("Dotcha Lab").font(.caption2).foregroundStyle(.secondary)
                Text(remote.status.title).font(.headline).minimumScaleFactor(0.7)
                if case .live(let muted, _) = remote.status {
                    Button {
                        if let command = remote.status.nextRequest { remote.send(command) }
                    } label: {
                        VStack {
                            Image(systemName: muted ? "mic.fill" : "mic.slash.fill").font(.title)
                            Text(muted ? "Unmute" : "Mute")
                        }.frame(maxWidth: .infinity, minHeight: 64)
                    }
                    .tint(muted ? .orange : .blue)
                } else if remote.changing || remote.status == .waiting {
                    ProgressView()
                } else {
                    Text("Start a local call in Dotcha Lab on iPhone.").font(.caption2)
                        .multilineTextAlignment(.center)
                    Button("Refresh") { remote.send(.status) }
                }
            }
            .task(id: phase) {
                guard phase == .active else { remote.invalidate(); return }
                while !Task.isCancelled {
                    remote.send(.status)
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                }
            }
        }
    }
}
