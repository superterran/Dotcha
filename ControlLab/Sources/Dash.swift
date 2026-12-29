import Foundation

extension GuidePage {
    func steps(for pair: TrialPair, smart: SmartTaps) -> [GuideStep] {
        guard pair == .dash else { return steps }
        let volume = [
            GuideStep("Single left", "speaker.wave.1", "Tap the left temple once to lower listening volume."),
            GuideStep("Single right", "speaker.wave.3", "Tap the right temple once to raise listening volume.")
        ]
        switch self {
        case .media:
            return [
                GuideStep("Double left", "playpause", "Tap the left temple twice to pause or resume."),
                GuideStep("Double right", "waveform", "Tap the right temple twice to invoke the phone assistant. Playback may stop."),
                GuideStep("Triple left", "backward.end", smart.callCommand == .previous
                          ? "Previous starts a local test call while the lab is visible." : "Previous changes the melody’s pitch."),
                GuideStep("Triple right", "forward.end", smart.callCommand == .next
                          ? "Next starts a local test call while the lab is visible." : "Next changes the melody’s pitch.")
            ] + volume
        case .call:
            return [steps[0], GuideStep("Triple left or right", "3.circle", "Try each side separately. Look for Previous or Next. In-call delivery is unknown.")] + volume + [
                GuideStep("Double either side", "phone.down", "Try last. Double-tapping either side can answer or end a call. Use the phone or Watch to mute the lab call.")
            ]
        case .buttons:
            return [GuideStep("Battery status", "battery.75percent", "Hold either side for three seconds while idle. Release at the beep. A long press can reject an incoming call.")]
        case .switchPair: return steps
        }
    }

    func intro(for pair: TrialPair, smart: SmartTaps) -> String {
        guard pair == .dash else { return intro(smart) }
        switch self {
        case .media: return "Choose Reebok Eyewear in Bluetooth, start the melody and try each temple separately."
        case .call: return "Use Start local call. No speech is sent. Volume taps do not mute. Double taps can hang up."
        case .buttons: return "Dash uses Bluetooth. Open Media for left and right temple controls. Avoid five rapid taps, which can reset the glasses."
        case .switchPair: return introduction
        }
    }
}
