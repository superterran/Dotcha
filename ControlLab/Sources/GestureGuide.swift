import SwiftUI

enum GuidePage: String, CaseIterable, Identifiable {
    case call = "Call", media = "Media", buttons = "Buttons", switchPair = "Switch"
    var id: Self { self }

    var introduction: String {
        switch self {
        case .call: "Start a local call. Nobody is dialed. The lab receives iOS call controls without recording or sending speech. No glasses gesture is assigned to mute."
        case .media: "End other calls. Choose your glasses in Control Center, then start the 30-second melody. Touch the outside of the right temple. Leave a couple of seconds between gestures."
        case .buttons: "Test one input at a time. Hardware and firmware determine which events reach the lab."
        case .switchPair: "Select Switch pairs on the main screen. Labels only organize notes. Watch In and Out to see where iOS actually sends audio."
        }
    }

    func intro(_ smart: SmartTaps) -> String {
        if self == .call && smart.enabled {
            return "Smart taps is on. Keep the lab visible. Try a single tap during a local call. Nobody is dialed and no speech is sent. Confirm mute on screen."
        }
        return introduction
    }

    func instructions(_ step: GuideStep, _ smart: SmartTaps) -> String {
        if self == .call && smart.enabled && step.title == "Single tap" {
            return "Tap once. Play, Pause or Play/pause requests a mute change. On Adventurer, Test touchpad can also deliver Select. Wait for CallKit · Mute before tapping again to unmute. If nothing arrives, try Test tap with melody. Tap once during the eight seconds of playback and check the result."
        }
        if self == .media && step.title == "Triple tap" && smart.callCommand == .next {
            return "Tap three times quickly. Expect Media · Previous and a change in pitch."
        }
        if self == .media, let command = smart.callCommand, step.title == smart.trigger.rawValue {
            return "While the lab is visible, try \(smart.trigger.rawValue.lowercased()). Media · \(command.rawValue) ends the melody and starts a local test call. Follow the Call guide for mute instructions. Nobody is dialed."
        }
        if self == .media && smart.callCommand == .next && step.title == "No response" {
            return "Next in Control Center can also send the command. Return to the lab to check Events. Smart taps starts a local call only while the lab is active."
        }
        return step.instructions
    }

    var steps: [GuideStep] {
        switch self {
        case .call:
            [
                .init("Mute on the phone", "mic.slash", "Tap Mute. Wait for Muted and CallKit · Mute. Tap Unmute and wait for Unmuted. Or use the Dotcha Lab Watch button or Toggle Lab Mute in Shortcuts. These controls apply only to lab calls."),
                .init("Single tap", "hand.tap", "Tap the right temple once. Watch for a new Media or CallKit event. Play/pause alone does not mute the call."),
                .init("Triple tap", "3.circle", "Tap three times quickly. Look for Previous or a CallKit event. During calls, iOS may send nothing."),
                .init("Swipe forward", "arrow.right", "Slide toward the lenses to raise listening volume. Check Events for System volume up. The mic state should stay the same."),
                .init("Swipe back", "arrow.left", "Slide toward your ear to lower listening volume. Even at zero, treat the mic as unmuted unless CallKit confirms mute."),
                .init("Long touch", "hand.point.up.left", "Optional. Hold the touchpad briefly, then release. Meta AI or a setup prompt may take over. This is separate from CallKit mute."),
                .init("Double tap", "phone.down", "Try this last. Two quick taps may end the call. Look for CallKit · End call. A hang-up is different from a mute."),
            ]
        case .media:
            [
                .init("Double tap", "forward.end", "Tap twice quickly. Expect Media · Next and a change in the melody’s pitch."),
                .init("Triple tap", "backward.end", "Tap three times quickly. Expect Media · Previous and a pitch change back to the other track."),
                .init("Single tap", "playpause", "Tap once to pause, then once more to resume. Look for Pause, Play or Play/pause. The countdown continues while paused."),
                .init("Swipe forward", "speaker.wave.3", "Slide toward the lenses. Listen for louder playback and check Events for System volume up."),
                .init("Swipe back", "speaker.wave.1", "Slide toward your ear. Listen for softer playback and check Events for System volume down. Volume changes do not increment command counts."),
                .init("Long touch", "hand.point.up.left", "Optional. Hold the right touchpad, then release. The built-in assistant or a configured shortcut may respond instead of the lab."),
                .init("Lock screen", "lock", "Lock the phone while the melody plays. Double-tap before it ends. Unlock and check Events for Next after the app became inactive."),
                .init("No response", "questionmark.circle", "In Control Center, find Dotcha · Control test and press Next during playback. If that works, compare the same gesture in a music app. Check the output if neither works."),
            ]
        case .buttons:
            [
                .init("Capture press", "camera", "On Adventurer, choose Test capture button. Wait for active. Press the top shutter once and look for captureButton · shortPress. The glasses can still take a photo."),
                .init("Capture double press", "2.circle", "Press the shutter twice quickly. Look for doublePress, two short presses or no event. Firmware may handle it instead."),
                .init("Capture hold", "video", "Optional. Hold the shutter, then release and look for hold. Native video may start. Press once to stop if recording."),
                .init("Touchpad", "hand.tap", "Choose Release inputs, then Test touchpad. Try one tap and one swipe separately. Watch for Meta events such as Select or a direction. A media command can arrive instead."),
                .init("Action button", "button.programmable", "Only if fitted. Release the previous input, select Test action button and press once. With Smart taps on, an Action event requests mute in a local call. A built-in action or setup prompt may appear instead."),
            ]
        case .switchPair:
            [
                .init("Fold", "eyeglasses", "Fold the pair you’re wearing. Check Events for a route change. A connected Adventurer may also report its hinge or wear state."),
                .init("Put on", "person.crop.circle", "Unfold and wear the next pair. Wait a few seconds. Check Out, then play the output cue in a local call."),
                .init("Change pair", "arrow.left.arrow.right", "During a local call use Refresh routes. If both inputs appear, tap Try for the other pair. Check In and Out and play the cue. Use system routing clears the preference."),
                .init("Lock screen", "lock", "Lock the phone during the trial, change pairs and unlock it. Compare Events before and after. iOS can suspend background delivery."),
                .init("No response", "questionmark.circle", "Select the glasses as the audio output in Control Center, then refresh. The lab can request only inputs iOS makes available."),
            ]
        }
    }
}

struct GuideStep: Identifiable {
    let title: String
    let symbol: String
    let instructions: String
    var id: String { title }

    init(_ title: String, _ symbol: String, _ instructions: String) {
        self.title = title
        self.symbol = symbol
        self.instructions = instructions
    }
}

struct MuteControls: View {
    let probe: ControlProbe
    var body: some View {
        Label(probe.muted ? "Muted" : "Unmuted", systemImage: probe.muted ? "mic.slash.fill" : "mic.fill")
            .font(.headline)
            .foregroundStyle(probe.muted ? Color.orange : .primary)
            .accessibilityIdentifier("muteState")
        Button { probe.requestMute() } label: {
            Label(probe.mutePending ? "Confirming…" : (probe.muted ? "Unmute" : "Mute"),
                  systemImage: probe.muted ? "mic.fill" : "mic.slash.fill")
                .font(.title.bold()).frame(maxWidth: .infinity, minHeight: 70)
        }
        .buttonStyle(.borderedProminent).tint(probe.muted ? .orange : .blue)
        .disabled(probe.mutePending)
        .accessibilityIdentifier("mute")
        if !probe.tapCheck.message.isEmpty {
            Text(probe.tapCheck.message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tapResult")
        }
        if probe.smart.enabled {
            if probe.tapCheck.running {
                Button("Stop melody") { probe.cancelTapCheck("Tap test canceled") }
            } else {
                Button("Test tap with melody · 8s") { probe.checkTap() }
                    .disabled(probe.mutePending)
                    .accessibilityIdentifier("tapCheck")
            }
        } else {
            Button("Enable Smart taps for mute") { probe.smart.enabled = true }
        }
    }
}

struct GestureGuide: View {
    let probe: ControlProbe
    @State var page: GuidePage
    @Environment(\.dismiss) private var dismiss
    @State private var marked: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("Test", selection: $page) {
                    ForEach(GuidePage.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).padding(.horizontal)
                if probe.mode != .idle || probe.listening || probe.results.total > 0 {
                    Text("\(probe.mode.rawValue) · \(probe.results.total) received")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if !probe.results.last.isEmpty {
                        Text(probe.results.last).font(.headline).accessibilityIdentifier("guideResult")
                    }
                }
                List {
                    Section {
                        Text(page.intro(for: probe.pair, smart: probe.smart)).accessibilityIdentifier("guideIntro")
                        if page == .call && probe.mode == .call { MuteControls(probe: probe) }
                        if page == .call || page == .media {
                            Text(probe.smart.enabled
                                 ? "Smart taps is on. Keep the lab visible and wait two seconds between gestures. Phone controls can also trigger actions."
                                 : "Smart taps is off. Enable it on the main screen to test lab mute and a local call shortcut.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if !probe.feedback.isEmpty { Text(probe.feedback).font(.subheadline) }
                        if page == .buttons && probe.pair != .dash {
                            if probe.pair == .audio {
                                Text("Ray-Ban Meta Audio uses Bluetooth in this lab. Press the action button once during playback and check Events. Meta AI may handle it. Check the button assignment in Meta AI.")
                            } else {
                                Text("Adventurer only. Connect through Meta AI first. Aim at a neutral surface. The glasses may capture photos or video even if the lab receives nothing.")
                            }
                        }
                        if probe.mode != .idle {
                            Button("Stop audio test", role: .destructive) { probe.stopAudio() }
                        }
                    }
                    if page != .buttons || probe.pair != .audio {
                        Section {
                            ForEach(page.steps(for: probe.pair, smart: probe.smart)) { step in
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(step.title, systemImage: step.symbol).font(.headline)
                                        .accessibilityIdentifier("step-" + step.title)
                                    Text(page.instructions(step, probe.smart)).font(.subheadline).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if step.title != "Mute on the phone" {
                                        Button(marked == step.id ? "Marked · tap to repeat" : "Mark attempt") {
                                            probe.note("Trying · \(step.title)")
                                            marked = step.id
                                        }
                                        .buttonStyle(.borderless)
                                        .font(.footnote.weight(.semibold))
                                        .accessibilityIdentifier("guideMark-" + step.title)
                                    }
                                }.padding(.vertical, 4)
                            }
                        } header: {
                            Text("Gestures and checks")
                        } footer: {
                            Text("Mark attempt adds a note. Only a new command changes the count. The phone can also send commands.")
                        }
                    }
                }
                .id(page)
            }
            .onChange(of: page) { _, _ in marked = nil }
            .onChange(of: probe.mode) { _, mode in
                if mode == .call && page == .media { page = .call }
            }
            .navigationTitle("Gesture guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.accessibilityIdentifier("guideDone") }
        }
    }
}
