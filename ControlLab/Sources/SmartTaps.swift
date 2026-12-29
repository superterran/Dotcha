import Foundation

// iOS reports media commands, not tap counts or a verified sender.
struct SmartTaps {
    enum Trigger: String, CaseIterable {
        case off = "Off", double = "Double tap", triple = "Triple tap"
        func label(for pair: TrialPair) -> String {
            guard pair == .dash else { return rawValue }
            switch self {
            case .off: return "Off"
            case .double: return "Triple right"
            case .triple: return "Triple left"
            }
        }
        var command: PlayerCommand? {
            switch self {
            case .off: nil
            case .double: .next
            case .triple: .previous
            }
        }
    }

    enum Action: Equatable { case observe, playback(PlayerCommand), localCall, mute }
    var enabled = false
    var trigger = Trigger.triple
    private var lastToggle: ContinuousClock.Instant?

    var callCommand: PlayerCommand? { enabled ? trigger.command : nil }

    func action(for command: PlayerCommand, mode: ControlProbe.Mode, foreground: Bool) -> Action {
        switch mode {
        case .media:
            if foreground && command == callCommand { return .localCall }
            return .playback(command)
        case .call where enabled && foreground:
            switch command {
            case .play, .pause, .toggle: return .mute
            default: return .observe
            }
        default: return .observe
        }
    }

    // A touchpad Select, an iOS command and a native mute callback can overlap.
    mutating func acceptMute(now: ContinuousClock.Instant = .now) -> Bool {
        if let lastToggle, now - lastToggle < .milliseconds(850) { return false }
        lastToggle = now
        return true
    }

    mutating func confirmedMute() { lastToggle = .now }
}
