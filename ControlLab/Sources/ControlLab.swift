import SwiftUI
import AVFoundation
import MWDATInputs

@main
struct ControlLabApp: App {
    @State private var probe = ControlProbe()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ControlLab(probe: probe)
                .task { probe.start() }
                .onOpenURL { url in Task { await probe.glasses.open(url) } }
                .onChange(of: phase) { _, new in
                    probe.note("App · \(new)")
                    if new == .active { probe.refresh() }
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
    @State private var marker = "Single tap"
    private let actions = ["Single tap", "Double tap", "Triple tap", "Long touch", "Swipe", "Button",
                           "Fold", "Put on", "Change pair", "Lock screen", "No response"]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Trial label", selection: $probe.pair) {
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
                    Text("The label is for notes. Commands can come from the phone too. Volume changes appear in Events.")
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
                            Button(probe.muted ? "Unmute in CallKit" : "Mute in CallKit") { probe.requestMute() }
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
                    if probe.mode == .media {
                        Text("Double-tap the right temple during the melody. Next changes its pitch. If nothing arrives, try Next in Control Center on Dotcha’s player. Avoid holding the touchpad.")
                    } else if probe.mode == .call {
                        Text("CallKit reports system controls only. The test does not record or transmit speech.")
                    } else {
                        Text("End voice calls first. Media plays a quiet 30-second melody. Double-tap the right temple while it plays. A local call tests system controls for two minutes.")
                    }
                }

                Section {
                    Picker("Gesture", selection: $marker) {
                        ForEach(actions, id: \.self) { Text($0).tag($0) }
                    }
                    Button { probe.note("Trying · \(marker)") } label: {
                        Label("Mark attempt", systemImage: "flag")
                    }.accessibilityIdentifier("mark")
                } footer: {
                    Text("Optional note only. Marking an attempt never counts as a received command.")
                }

                Section {
                    if probe.pair == .audio {
                        Text("Ray-Ban Meta Audio uses Bluetooth only. Skip Meta registration. Assistant controls may still open Meta AI.")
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
                    Text(probe.pair == .audio ? "Ray-Ban Meta Audio" : "Meta inputs · Adventurer")
                } footer: {
                    if probe.pair != .audio {
                        Text("Optional. One input at a time for two minutes. The frames can still take photos or video if a press isn’t intercepted.")
                    }
                }
                Button("Reset counters") { probe.clearResults() }
                Button("Refresh routes") { probe.refresh(force: true) }
                Button("Stop all tests", role: .destructive) { probe.stopInputs(); probe.stopAudio() }
            }
            .navigationTitle("Control lab · 2")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: probe.pair) { _, pair in
                if pair == .audio && probe.listening { probe.stopInputs("Switched to Bluetooth only") }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Events") { showLog = true }.accessibilityIdentifier("events")
                }
            }
            .sheet(isPresented: $showLog) {
                NavigationStack {
                    List {
                        Section {
                            ShareLink(item: probe.log.report) {
                                Label("Share report", systemImage: "square.and.arrow.up")
                            }
                            Button("Clear events", role: .destructive) { clear = true }
                                .accessibilityIdentifier("clear")
                        } footer: {
                            Text("Newest first. The last 400 events stay in memory until you quit. Shared reports use port numbers instead of device names.")
                        }
                        ForEach(probe.log.entries.reversed()) { entry in
                            Text(entry.text).font(.footnote.monospacedDigit()).textSelection(.enabled)
                        }
                    }
                    .navigationTitle("Events")
                    .toolbar { Button("Done") { showLog = false }.accessibilityIdentifier("done") }
                    .confirmationDialog("Clear the event log?", isPresented: $clear) {
                        Button("Clear log", role: .destructive) { probe.log = ProbeLog() }
                    }
                }
            }
        }
    }
}
