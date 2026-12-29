import Foundation

// Track the current attempt separately from the lifetime command counters.
// An app input mute notification and a confirmed CallKit action are different signals.
struct TapCheck {
    private(set) var running = false
    private(set) var message = ""
    private var request: String?
    private var observation: String?

    mutating func begin() {
        self = TapCheck()
        running = true
        message = "Starting melody…"
    }

    mutating func ready() {
        guard running, observation == nil else { return }
        message = "Tap the right temple once during the melody."
    }

    mutating func observed(_ detail: String) {
        guard request == nil else { return }
        observation = detail
        message = detail
    }

    mutating func requested(_ source: String, muted: Bool) {
        running = false
        request = source
        message = source + (muted ? " → mute requested" : " → unmute requested")
    }

    mutating func confirmed(_ muted: Bool) {
        running = false
        message = (request.map { $0 + " → " } ?? "") + (muted ? "CallKit · Mute" : "CallKit · Unmute")
        request = nil
    }

    mutating func finish(_ reason: String? = nil) {
        guard running else { return }
        running = false
        message = reason ?? observation ?? "No command reached the lab in 8 seconds. Try Mute in CallKit as a control."
    }
}
