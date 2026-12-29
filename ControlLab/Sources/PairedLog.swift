import Foundation
import Observation

// One bounded snapshot in the app's protected, non-backed-up cache. A paired
// development Mac can read it with devicectl. The app has no log server.
@MainActor @Observable
final class PairedLog {
    private let url: URL
    private var pending: Task<Void, Never>?
    private(set) var enabled = false
    private(set) var error = false

    init(directory: URL = .cachesDirectory) {
        url = directory.appendingPathComponent("ControlLab-events.log")
    }

    func setEnabled(_ value: Bool, log: ProbeLog) {
        pending?.cancel()
        pending = nil
        enabled = value
        if value { write(log) }
        else { erase() }
    }

    func erase() {
        pending?.cancel()
        pending = nil
        do {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            error = false
        } catch { self.error = true }
    }

    func schedule(_ snapshot: @escaping @MainActor () -> ProbeLog?) {
        guard enabled, pending == nil else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard let self, self.enabled else { return }
            self.pending = nil
            if let log = snapshot() { self.write(log) }
        }
    }

    func write(_ log: ProbeLog) {
        guard enabled else { return }
        do {
            try Data(log.report.utf8).write(to: url, options: [.atomic, .completeFileProtection])
            error = false
        } catch { self.error = true }
    }
}
