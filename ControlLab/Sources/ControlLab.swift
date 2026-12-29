import SwiftUI
import AVFoundation
import MWDATInputs

@main
struct ControlLabApp: App {
    @State private var probe = ControlProbe.shared
    init() { ControlProbe.shared.start() }
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ControlLab(probe: probe)
                .task { probe.start() }
                .onOpenURL { url in Task { await probe.glasses.open(url) } }
                .onChange(of: phase) { _, new in
                    probe.note("App · \(new)")
                    if new == .active { probe.refresh() }
                    else {
                        probe.cancelTapCheck("Tap test interrupted · keep the lab visible")
                        probe.pairedLog.write(probe.log)
                    }
                }
                .onChange(of: probe.hardware) { _, state in probe.note("Meta · \(state)") }
                .onChange(of: probe.glasses.glassesID) { _, _ in
                    if probe.listening { probe.stopInputs("Device changed") }
                    probe.note("Meta device changed")
                }
        }
    }
}

struct ControlLab: View {
    @Bindable var probe: ControlProbe
    @State private var showLog = false
    @State private var clear = false
    @State private var guide: GuidePage?
    @State private var marker = "Single tap"
    private var suggestedPage: GuidePage {
        if probe.mode == .call || probe.mode == .dialing { return .call }
        if probe.mode == .media || probe.mode == .preparing { return .media }
        if probe.listening { return .buttons }
        if probe.pair == .switching { return .switchPair }
        return .call
    }

    private var steps: [GuideStep] {
        var seen = Set<String>()
        return ([suggestedPage] + GuidePage.allCases)
            .filter { $0 != .buttons || probe.pair != .audio }
            .flatMap { $0.steps(for: probe.pair, smart: probe.smart) }
            .filter { $0.title != "Mute on the phone" && seen.insert($0.id).inserted }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Glasses", selection: $probe.pair) {
                        ForEach(TrialPair.allCases, id: \.self) { pair in Text(pair.rawValue).tag(pair) }
                    }
                    Label(probe.route, systemImage: "headphones")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    if !probe.bluetooth {
                        Text("No Bluetooth output. Choose your glasses in Control Center.").foregroundStyle(.orange)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Label(probe.results.total == 0 ? "No commands received" : probe.results.last,
                              systemImage: probe.results.total == 0 ? "waveform" : "checkmark.circle.fill")
                            .font(.headline).foregroundStyle(probe.results.total == 0 ? Color.secondary : .green)
                            .accessibilityIdentifier("lastCommand")
                        Text("Media \(probe.results.media)  ·  Meta \(probe.results.inputs)  ·  CallKit \(probe.results.calls)")
                            .font(.subheadline.monospacedDigit())
                            .accessibilityIdentifier("counts")
                    }
                } footer: {
                    if probe.pairedLog.error {
                        Text("Paired log unavailable. Check Events.").foregroundStyle(.orange)
                    } else if probe.pairedLog.enabled {
                        Label("Paired Mac log on · Manage in Events", systemImage: "desktopcomputer")
                    } else {
                        Text("Profiles change the guide. Choose the actual output in Control Center.")
                    }
                }

                Section {
                    if probe.mode == .idle {
                        Button { Task { await probe.media() } } label: { Label("Test media controls", systemImage: "play.circle") }
                            .accessibilityIdentifier("media")
                        Button { Task { await probe.call() } } label: {
                            Label("Start local call", systemImage: "phone")
                        }
                    } else {
                        if probe.mode == .media {
                            Text("\(probe.playing ? "Playing" : "Paused") · \(probe.remaining)s left")
                                .font(.headline.monospacedDigit())
                                .accessibilityIdentifier("timer")
                            Button(probe.playing ? "Pause melody" : "Resume melody") {
                                Task { await probe.control(.toggle) }
                            }.accessibilityIdentifier("toggle")
                        }
                        if probe.mode == .call {
                            MuteControls(probe: probe)
                            Button("Play output cue") { Task { await probe.checkOutput() } }
                            ForEach(probe.inputs, id: \.uid) { port in
                                Button("Try \(port.portName)") { probe.select(port) }
                            }
                            if probe.inputs.isEmpty { Text("No Bluetooth call inputs available").foregroundStyle(.secondary) }
                            Button("Use system routing") { probe.select(nil) }
                            if !probe.selection.isEmpty { Text(probe.selection) }
                        }
                        Button("Stop audio test", role: .destructive) { probe.stopAudio() }
                            .accessibilityIdentifier("stopAudio")
                    }
                    if !probe.feedback.isEmpty { Text(probe.feedback).font(.subheadline) }
                } header: {
                    Text("Audio · \(probe.mode.rawValue)")
                } footer: {
                    if probe.pair == .dash {
                        Text(probe.mode == .call ? "Double taps can end the call. Use Mute below the call status." : "Double left plays or pauses. Double right opens the assistant. Triple left sends Previous and triple right sends Next.")
                    } else if probe.mode == .media {
                        if let command = probe.smart.callCommand {
                            Text("\(probe.smart.trigger.label(for: probe.pair)) during playback to test a local call via \(command.rawValue). Keep the lab visible. Single tap plays or pauses.")
                        } else {
                            Text("Double-tap the right temple. Next changes the pitch. If nothing arrives, try Next in Control Center on Dotcha’s player.")
                        }
                    } else if probe.mode == .call {
                        if probe.smart.enabled {
                            Text("Tap once, then wait for Muted. Tap again to unmute. If no command arrives, use the button above. Double-tap can end the call.")
                        } else {
                            Text("No mute gesture is assigned. Tap Mute in CallKit and wait for Muted. Unmute, then try one tap and three taps. Double-tap last because it can end the call.")
                        }
                    } else {
                        Text("Media plays a 30-second melody. Start local call to test mute for two minutes without sending speech. Open Guide for the gestures and expected results.")
                    }
                }

                if probe.mode == .idle {
                    Section {
                        Button { probe.checkSession() } label: {
                            Label("Check current session", systemImage: "waveform")
                        }.accessibilityIdentifier("sessionCheck")
                        if !probe.sessionSummary.isEmpty {
                            Text(probe.sessionSummary).font(.subheadline).accessibilityIdentifier("sessionSummary")
                        }
                    } footer: {
                        Text("Read-only. Lab mute controls only the local call. Use ChatGPT’s microphone for a Dot session.")
                    }
                }
                Section {
                    Toggle("Smart taps", isOn: $probe.smart.enabled)
                        .accessibilityIdentifier("smartTaps")
                    if probe.smart.enabled {
                        Picker("Start local call", selection: $probe.smart.trigger) {
                            ForEach(SmartTaps.Trigger.allCases, id: \.self) { Text($0.label(for: probe.pair)).tag($0) }
                        }.accessibilityIdentifier("callTrigger")
                    }
                } footer: {
                    if probe.smart.enabled {
                        Text(probe.pair == .dash ? "Keep the lab visible. Choose which track command starts a local test. In-call gestures may differ." : "Play or Pause can request lab mute. An active Meta action button test can too. Keep the lab visible. Phone controls can trigger the same actions.")
                        if let command = probe.smart.callCommand {
                            Text("During the melody, \(probe.smart.trigger.label(for: probe.pair).lowercased()) sends \(command.rawValue) if supported. This starts a local call.")
                        }
                    } else {
                        Text("Enable to test local mute and a call shortcut during playback.")
                    }
                }

                Section {
                    Picker("Gesture", selection: $marker) {
                        ForEach(steps) { Text($0.title).tag($0.title) }
                    }
                    if let step = steps.first(where: { $0.title == marker }) {
                        Text(suggestedPage.instructions(step, probe.smart)).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button { probe.note("Trying · \(marker)") } label: {
                        Label("Mark attempt", systemImage: "flag")
                    }.accessibilityIdentifier("mark")
                } footer: {
                    Text("Optional note only. Marking an attempt never counts as a received command.")
                }

                Section {
                    if probe.pair == .dash {
                        Text("Dash uses Bluetooth. Choose Reebok Eyewear in Settings. No Meta registration needed.")
                    } else if probe.pair == .audio {
                        Text("Ray-Ban Meta Audio uses Bluetooth only. Skip Meta registration. Assistant controls may still open Meta AI.")
                    } else if probe.pair == .switching {
                        Text("Use the route controls in a local call. Select Adventurer for direct Meta inputs.")
                    } else {
                        #if targetEnvironment(simulator)
                        Text("Meta inputs require a physical iPhone.")
                        #else
                        if !probe.glasses.registered {
                            Button("Connect through Meta AI") { Task { await probe.glasses.register() } }
                                .disabled(probe.glasses.registering)
                        } else {
                            Text(probe.glasses.deviceName ?? "No active glasses")
                            Text(probe.hardware).foregroundStyle(.secondary)
                            Text(probe.metaStatus).font(.subheadline)
                            if probe.listening {
                                Button("Release inputs", role: .destructive) { probe.stopInputs() }
                            } else {
                                Group {
                                    Button("Test capture button") { probe.startInputs(.captureButton) }
                                    Button("Test touchpad") { probe.startInputs(.captouch) }
                                    Button("Test action button") { probe.startInputs(.actionButton) }
                                }.disabled(probe.glasses.glassesLinked != true)
                            }
                        }
                        if let issue = probe.glasses.issue { Text(issue).font(.footnote) }
                        #endif
                    }
                } header: {
                    Text(probe.pair == .dash ? "Reebok Dash" : (probe.pair == .audio ? "Ray-Ban Meta Audio" : "Meta inputs · Adventurer"))
                } footer: {
                    if probe.pair == .adventurer {
                        Text("Optional. One input at a time for two minutes. The frames can still take photos or video if a press isn’t intercepted.")
                    }
                }
                Button("Reset counters") { probe.clearResults() }
                Button("Refresh routes") { probe.refresh(force: true) }
                Button("Stop all tests", role: .destructive) { probe.stopInputs(); probe.stopAudio() }
            }
            .navigationTitle("Control lab · 5")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: probe.smart.enabled) { _, enabled in
                probe.logSettings()
                if !enabled { probe.cancelTapCheck("Smart taps turned off") }
            }
            .onChange(of: probe.smart.trigger) { _, _ in probe.logSettings() }
            .onChange(of: probe.pair) { _, pair in
                marker = pair == .dash ? "Single left" : "Single tap"
                if pair != .adventurer && probe.listening { probe.stopInputs("Switched to Bluetooth only") }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Guide") { guide = suggestedPage }.accessibilityIdentifier("guide")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Events") { showLog = true }.accessibilityIdentifier("events")
                }
            }
            .sheet(item: $guide) { page in GestureGuide(probe: probe, page: page) }
            .sheet(isPresented: $showLog) {
                NavigationStack {
                    List {
                        Section {
                            Toggle("Paired Mac log", isOn: Binding(
                                get: { probe.pairedLog.enabled },
                                set: { probe.pairedLog.setEnabled($0, log: probe.log) }
                            )).accessibilityIdentifier("pairedLog")
                            if probe.pairedLog.error { Text("Could not update the log cache. Unlock and try again.") }
                            ShareLink(item: probe.log.report) {
                                Label("Share report", systemImage: "square.and.arrow.up")
                            }
                            Button("Clear events", role: .destructive) { clear = true }
                                .accessibilityIdentifier("clear")
                        } footer: {
                            Text("Newest first. Paired Mac log saves up to 400 events in this app’s protected cache for a paired development Mac. No audio or device names. Turn off or clear to erase the snapshot.")
                        }
                        ForEach(probe.log.entries.reversed()) { entry in
                            Text(entry.text).font(.footnote.monospacedDigit()).textSelection(.enabled)
                        }
                    }
                    .navigationTitle("Events")
                    .toolbar { Button("Done") { showLog = false }.accessibilityIdentifier("done") }
                    .confirmationDialog("Clear the event log?", isPresented: $clear) {
                        Button("Clear log", role: .destructive) { probe.clearLog() }
                    }
                }
            }
        }
    }
}
