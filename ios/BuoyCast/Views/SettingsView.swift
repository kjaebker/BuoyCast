import SwiftUI

/// Everything configurable in one place: this device, the Pi's settings,
/// integrations, software and the system.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var heartRate: HeartRateCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var status: PiSystemStatus?
    @State private var piSettings: PiSettings?
    @State private var strava: StravaStatus?
    @State private var exportInfo: ExportInfo?
    @State private var update: UpdateInfo?
    @State private var checkingUpdate = false
    @State private var confirm: Confirm?

    enum Confirm: String, Identifiable {
        case resetS4, forceReset, installUpdate, restartService, reboot, disconnectStrava
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                deviceSection
                healthSection
                heartRateSection
                rowerSection
                if strava?.configured == true { stravaSection }
                if let info = exportInfo, info.configured { exportSection(info) }
                softwareSection
                systemSection
                addressSection
                if let error = model.commandError {
                    Section { Text(error).foregroundStyle(Theme.heart) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .refreshable { await load() }
            .task { await load() }
            .onChange(of: scenePhase) { _, phase in
                // Back from signing in to Strava in Safari.
                if phase == .active { Task { await load() } }
            }
            .confirmationDialog(confirmTitle, isPresented: Binding(
                get: { confirm != nil }, set: { if !$0 { confirm = nil } }
            ), titleVisibility: .visible, presenting: confirm) { which in
                Button(confirmAction(which), role: .destructive) { run(which) }
            } message: { which in
                Text(confirmMessage(which))
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.primary)
    }

    // MARK: Sections

    private var deviceSection: some View {
        Section {
            Toggle("Send Apple heart rate", isOn: $prefs.sendHeartRate)
                .frame(minHeight: 48)
            if prefs.sendHeartRate {
                Picker("From", selection: $prefs.heartRateDevice) {
                    ForEach(Preferences.HeartRateDevice.allCases) { Text($0.label).tag($0) }
                }
                .frame(minHeight: 48)
                LabeledContent("Now", value: appleHRText)
            }
            Toggle("Lock Screen live activity", isOn: $prefs.liveActivity)
                .frame(minHeight: 48)
            Toggle("Lock to portrait", isOn: $prefs.portraitLock)
                .frame(minHeight: 48)
        } header: {
            Text("This device")
        } footer: {
            Text("Automatic uses your Apple Watch when it starts, otherwise AirPods Pro 3. On iPad, Watch heart rate needs the paired iPhone nearby.")
        }
    }

    private var healthSection: some View {
        Section {
            Toggle("Save rows to Apple Health", isOn: $prefs.saveToHealth)
                .frame(minHeight: 48)
        } header: {
            Text("Apple Health")
        } footer: {
            Text("Off: nothing is saved to Health. If Strava also imports from Apple Health, turn this or the Strava upload off to avoid the same row twice.")
        }
    }

    private var heartRateSection: some View {
        Section {
            Picker("Preferred", selection: Binding(
                get: { piSettings?.preferredHrSource ?? "apple" },
                set: { v in
                    piSettings?.preferredHrSource = v
                    Task { await model.perform { try await $0.updateSettings(preferredHRSource: v) } }
                }
            )) {
                Text("Watch / AirPods").tag("apple")
                Text("TICKR").tag("tickr")
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 48)
            .disabled(piSettings == nil)
            HStack {
                Label(status?.tickrConnected == true ? "TICKR connected" : "TICKR not connected",
                      systemImage: status?.tickrConnected == true ? "heart.fill" : "heart.slash")
                    .foregroundStyle(status?.tickrConnected == true ? Theme.heart : Theme.mutedForeground)
                Spacer()
                Button(status?.tickrPaused == true ? "Resume" : "Pause") {
                    let paused = status?.tickrPaused == true
                    Task {
                        await model.perform { paused ? try await $0.connectTICKR() : try await $0.disconnectTICKR() }
                        await load()
                    }
                }
                .buttonStyle(.bordered)
            }
            .frame(minHeight: 48)
        } header: {
            Text("Heart rate")
        } footer: {
            Text("When both are sending, the preferred one wins and the other takes over if it goes quiet. TICKR: \(status?.tickrPaused == true ? "reading paused" : "reconnects automatically").")
        }
    }

    private var rowerSection: some View {
        Section("Rower") {
            HStack {
                Label(status?.s4Connected == true ? "S4 connected" : "S4 not connected",
                      systemImage: status?.s4Connected == true ? "dot.radiowaves.left.and.right" : "wifi.slash")
                    .foregroundStyle(status?.s4Connected == true ? Theme.teal : Theme.mutedForeground)
                Spacer()
                Button("Reset S4") { confirm = .resetS4 }.buttonStyle(.bordered)
            }
            .frame(minHeight: 48)
            LabeledContent("Workout", value: stateText(status?.workoutState ?? model.workoutState))
            if (status?.workoutState ?? model.workoutState) != .idle {
                Button("Force reset to idle", role: .destructive) { confirm = .forceReset }
                    .frame(minHeight: 48)
            }
        }
    }

    private var stravaSection: some View {
        Section {
            if strava?.connected == true {
                LabeledContent("Connected", value: strava?.athleteName ?? "Yes")
                Toggle("Include heart rate", isOn: Binding(
                    get: { piSettings?.includeHrInStravaUpload ?? true },
                    set: { v in
                        piSettings?.includeHrInStravaUpload = v
                        Task { await model.perform { try await $0.updateSettings(includeHR: v) } }
                    }
                ))
                .frame(minHeight: 48)
                Button("Disconnect Strava", role: .destructive) { confirm = .disconnectStrava }
                    .frame(minHeight: 48)
            } else {
                Button {
                    Task {
                        if let api = model.api, let url = try? await api.stravaAuthURL() { openURL(url) }
                    }
                } label: {
                    Label("Connect Strava", systemImage: "link").frame(minHeight: 48)
                }
            }
        } header: {
            Text("Strava")
        } footer: {
            Text(strava?.connected == true
                 ? "Upload from the finish screen or Workout history. Include heart rate is the default for each upload."
                 : "Opens Strava in Safari to sign in. Come back here when it says you're connected.")
        }
    }

    private func exportSection(_ info: ExportInfo) -> some View {
        Section {
            LabeledContent("Sends to", value: info.targetHost)
            LabeledContent("Format", value: info.format.uppercased())
            LabeledContent("Auto-send", value: info.autoSend ? "On" : "Off")
            LabeledContent("Status", value: exportCounts(info))
        } header: {
            Text("Workout export")
        } footer: {
            Text("Set up in config.toml on the Pi. See docs/export.md.")
        }
    }

    private var softwareSection: some View {
        Section("BuoyCast software") {
            if let u = update {
                LabeledContent("Installed", value: u.currentVersion)
                if let error = u.error {
                    Text(error).foregroundStyle(Theme.heart)
                } else if u.updateAvailable, let latest = u.latestVersion {
                    LabeledContent("Available", value: latest)
                    if let notes = u.releaseNotes, !notes.isEmpty {
                        Text(notes).font(.footnote).foregroundStyle(Theme.mutedForeground).lineLimit(8)
                    }
                    if u.canSelfUpdate {
                        Button("Install \(latest)") { confirm = .installUpdate }.frame(minHeight: 48)
                    } else {
                        Text("Updating from here needs an install made by install.sh.")
                            .font(.footnote).foregroundStyle(Theme.mutedForeground)
                    }
                } else {
                    Label("Up to date", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
                }
            }
            Button(checkingUpdate ? "Checking…" : "Check for updates") {
                checkingUpdate = true
                Task {
                    await model.perform { update = try await $0.checkForUpdate() }
                    checkingUpdate = false
                }
            }
            .frame(minHeight: 48)
            .disabled(checkingUpdate)
        }
    }

    private var systemSection: some View {
        Section("System") {
            NavigationLink("Logs") { LogsView() }.frame(minHeight: 48)
            if let s = status { LabeledContent("Uptime", value: Format.time(s.uptimeSeconds)) }
            Button("Restart BuoyCast") { confirm = .restartService }.frame(minHeight: 48)
            Button("Restart the Pi", role: .destructive) { confirm = .reboot }.frame(minHeight: 48)
        }
    }

    private var addressSection: some View {
        Section("Connection") {
            LabeledContent("Address", value: prefs.piURL?.absoluteString ?? "None")
            LabeledContent("Status", value: model.piConnected ? "Connected" : "Reconnecting…")
            Button("Choose another rower", role: .destructive) {
                model.forgetPi()
                dismiss()
            }
            .frame(minHeight: 48)
        }
    }

    // MARK: Helpers

    private var appleHRText: String {
        if let problem = heartRate.problem { return problem }
        guard let source = heartRate.activeSource else {
            return model.workoutState.isRunning ? "Waiting for heart rate" : "Starts with your row"
        }
        let name = source == .watch ? "Apple Watch" : "AirPods"
        return heartRate.lastBPM.map { "\($0) bpm from \(name)" } ?? name
    }

    private func stateText(_ s: PiWorkoutState) -> String {
        switch s {
        case .idle: "Ready"
        case .active: "Rowing"
        case .paused: "Paused"
        case .summary: "Finished"
        }
    }

    private func exportCounts(_ info: ExportInfo) -> String {
        let parts = [("SENT", "sent"), ("PENDING", "queued"), ("FAILED", "retrying"), ("REJECTED", "rejected")]
            .compactMap { key, word in info.counts[key].flatMap { $0 > 0 ? "\($0) \(word)" : nil } }
        return parts.isEmpty ? "Nothing sent yet" : parts.joined(separator: " · ")
    }

    private var confirmTitle: String {
        switch confirm {
        case .resetS4: "Reset the S4?"
        case .forceReset: "Force reset to idle?"
        case .installUpdate: "Install the update?"
        case .restartService: "Restart BuoyCast?"
        case .reboot: "Restart the Pi?"
        case .disconnectStrava: "Disconnect Strava?"
        case nil: ""
        }
    }

    private func confirmAction(_ c: Confirm) -> String {
        switch c {
        case .resetS4: "Reset"
        case .forceReset: "Force reset"
        case .installUpdate: "Install"
        case .restartService: "Restart"
        case .reboot: "Restart Pi"
        case .disconnectStrava: "Disconnect"
        }
    }

    private func confirmMessage(_ c: Confirm) -> String {
        switch c {
        case .resetS4: "Clears the rowing data in the monitor's memory."
        case .forceReset: "A running workout is ended and saved."
        case .installUpdate: "BuoyCast restarts and reconnects by itself."
        case .restartService: "The app reconnects by itself in a few seconds."
        case .reboot: "The rower is unavailable for about 30 seconds."
        case .disconnectStrava: "Workouts stop uploading until you connect again."
        }
    }

    private func run(_ c: Confirm) {
        Task {
            await model.perform { api in
                switch c {
                case .resetS4: try await api.resetS4()
                case .forceReset: try await api.forceResetWorkout()
                case .installUpdate: try await api.installUpdate()
                case .restartService: try await api.restartService()
                case .reboot: try await api.reboot()
                case .disconnectStrava: try await api.disconnectStrava()
                }
            }
            await load()
        }
    }

    private func load() async {
        guard let api = model.api else { return }
        async let st = try? api.status()
        async let se = try? api.settings()
        async let sv = try? api.stravaStatus()
        async let ex = try? api.exportInfo()
        status = await st
        piSettings = await se
        strava = await sv
        exportInfo = await ex
    }
}

/// The Pi's recent log lines (journald).
struct LogsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(error ?? (text.isEmpty ? "Loading…" : text))
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(error == nil ? Theme.foreground : Theme.heart)
                .textSelection(.enabled)
                .padding()
        }
        .defaultScrollAnchor(.bottom)
        .background(Theme.background)
        .navigationTitle("Logs")
        .toolbar {
            ToolbarItem {
                Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Reload")
            }
            ToolbarItem {
                ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }
                    .disabled(text.isEmpty)
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let api = model.api else { return }
        do {
            text = try await api.logs(lines: 300)
            error = nil
        } catch {
            self.error = "Couldn't load logs: \(error.localizedDescription)"
        }
    }
}
