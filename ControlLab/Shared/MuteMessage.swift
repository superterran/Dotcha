import Foundation

// A revision belongs to one state of one lab call. A delayed button press
// must never toggle a later call or reverse a change made on the phone.
enum MuteRequest: Codable, Sendable, Equatable {
    case status
    case setMuted(Bool, revision: UUID)
}

enum MuteStatus: Codable, Sendable, Equatable {
    case unavailable, waiting, noLabCall, rejected
    case live(muted: Bool, revision: UUID)

    var nextRequest: MuteRequest? {
        guard case let .live(muted, revision) = self else { return nil }
        return .setMuted(!muted, revision: revision)
    }

    var title: String {
        switch self {
        case .unavailable: "Phone unavailable"
        case .waiting: "Checking…"
        case .noLabCall: "No lab call"
        case .rejected: "Change unconfirmed"
        case .live(let muted, _): muted ? "Muted" : "Unmuted"
        }
    }
}
