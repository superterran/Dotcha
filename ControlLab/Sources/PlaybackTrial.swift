import AVFoundation
import Foundation

enum PlayerCommand: String, Sendable {
    case play = "Play", pause = "Pause", toggle = "Play/pause", stop = "Stop"
    case next = "Next", previous = "Previous"
}

// User annotations, device state and system volume are deliberately separate
// from actual command callbacks. iOS doesn't tell us who sent a media command.
struct TrialResults {
    private(set) var media = 0
    private(set) var inputs = 0
    private(set) var calls = 0
    private(set) var last = ""
    var total: Int { media + inputs + calls }

    enum Source: String { case player = "Media", meta = "Meta", call = "CallKit" }
    mutating func receive(_ detail: String, from source: Source) {
        switch source {
        case .player: media += 1
        case .meta: inputs += 1
        case .call: calls += 1
        }
        last = "\(source.rawValue) · \(detail)"
    }
}

// A quiet, locally synthesized four-second reference melody. Two different
// registers make Next and Previous audible without accessing a music library.
enum TrialTrack {
    static func wave(high: Bool) -> Data {
        let rate = 16000
        let notes = [220.0, 329.63, 440.0, 293.66, 261.63, 329.63, 392.0, 293.66]
        let length = rate / 2
        let bytes = notes.count * length * 2
        var data = Data()
        func word<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        word(UInt32(36 + bytes))
        data.append(contentsOf: "WAVEfmt ".utf8)
        word(UInt32(16))
        word(UInt16(1))
        word(UInt16(1))
        word(UInt32(rate))
        word(UInt32(rate * 2))
        word(UInt16(2))
        word(UInt16(16))
        data.append(contentsOf: "data".utf8)
        word(UInt32(bytes))
        for note in notes {
            let frequency = high ? note * 1.5 : note
            for i in 0..<length {
                let t = Double(i) / Double(rate)
                let envelope = min(1, t * 70, (0.5 - t) * 30) * exp(-4 * t)
                word(Int16(4800 * envelope * sin(2 * Double.pi * frequency * t)))
            }
        }
        return data
    }
}

actor TrialPlayer {
    private var tracks = [AVAudioPlayer]()
    private var index = 0
    private var closed = false

    func start() throws {
        guard !closed else { throw CancellationError() }
        tracks = try [false, true].map { high in
            let track = try AVAudioPlayer(data: TrialTrack.wave(high: high))
            track.numberOfLoops = 7
            track.prepareToPlay()
            return track
        }
        guard tracks[0].play() else { throw CocoaError(.fileReadUnknown) }
    }

    func perform(_ command: PlayerCommand) -> Bool {
        guard !closed, !tracks.isEmpty else { return false }
        let current = tracks[index]
        switch command {
        case .pause, .stop: current.pause()
        case .play: current.play()
        case .toggle: if current.isPlaying { current.pause() } else { current.play() }
        case .next, .previous:
            current.stop()
            index = 1 - index
            tracks[index].currentTime = 0
            tracks[index].play()
        }
        return tracks[index].isPlaying
    }

    func close() {
        closed = true
        for track in tracks { track.stop() }
        tracks.removeAll()
    }
}
