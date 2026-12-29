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
                    if let latest = probe.log.entries.last {
                        Text(latest.text).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .accessibilityIdentifier("lastEvent")
                    }
                } footer: {
                    Text("Choose a label for your notes. It won’t switch Bluetooth. Check the actual input and output above.")
                }

                Section {
                    if probe.mode == .idle {
                        Button { Task { await probe.media() } } label: { Label("Test media controls", systemImage: "play.circle") }
                            .accessibilityIdentifier("media")
                        Button { Task { await probe.call() } } label: {
                            Label("Start local call", systemImage: "phone")
                        }
                    } else {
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
                    Text("Pause other players first. Media plays a short cue. The two-minute CallKit test uses the call audio route without recording or sending speech. Try taps and swipes, then check Events.")
                }

                Section {
                    Picker("Gesture", selection: $marker) {
                        ForEach(actions, id: \.self) { Text($0).tag($0) }
                    }
                    Button { probe.note("Trying · \(marker)") } label: {
                        Label("Mark attempt", systemImage: "flag")
                    }.accessibilityIdentifier("mark")
                } footer: {
                    Text("Mark each gesture just before trying it. A missing event can also mean iOS or the glasses handled it.")
                }

                Section {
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
                } header: {
                    Text("Meta inputs · Adventurer")
                } footer: {
                    Text("Optional. One input at a time, for up to two minutes. Native controls may change during a test. This app takes no photos. The frames may still capture normally if a press isn’t intercepted.")
                }
                Button("Refresh routes") { probe.refresh(force: true) }
                Button("Stop all tests", role: .destructive) { probe.stopInputs(); probe.stopAudio() }
            }
            .navigationTitle("Control lab")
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
