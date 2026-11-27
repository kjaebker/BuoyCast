import SwiftUI

/// Settings that belong to this device (the Pi's own settings stay in the dashboard).
struct AppSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var heartRate: HeartRateCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Send Apple heart rate", isOn: $prefs.sendHeartRate)
                        .frame(minHeight: 48)
                    if prefs.sendHeartRate {
                        Picker("From", selection: $prefs.heartRateDevice) {
                            ForEach(Preferences.HeartRateDevice.allCases) { Text($0.label).tag($0) }
                        }
                        .frame(minHeight: 48)
                        LabeledContent("Now", value: statusText)
                    }
                } header: {
                    Text("Heart rate")
                } footer: {
                    Text("Automatic uses your Apple Watch when it starts, otherwise AirPods Pro 3. On iPad, Watch heart rate needs the paired iPhone nearby. Which source wins over a TICKR is set in the dashboard's Settings.")
                }

                Section {
                    Toggle("Save rows to Apple Health", isOn: $prefs.saveToHealth)
                        .frame(minHeight: 48)
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Off: nothing is saved to Health. If Strava also imports from Apple Health, turn this or BuoyCast's Strava upload off to avoid the same row twice.")
                }

                Section {
                    Toggle("Native workout screen", isOn: $prefs.nativeWorkoutScreen)
                        .frame(minHeight: 48)
                    Toggle("Lock Screen live activity", isOn: $prefs.liveActivity)
                        .frame(minHeight: 48)
                } header: {
                    Text("While rowing")
                } footer: {
                    Text("The native screen has bigger numbers, a live chart and a buzz at every 500 m. You can switch to the dashboard mid-row. The live activity shows pace, time and heart rate on the Lock Screen and in the Dynamic Island.")
                }

                Section("Rower") {
                    LabeledContent("Address", value: prefs.piURL?.absoluteString ?? "None")
                    LabeledContent("Connection", value: model.piConnected ? "Connected" : "Reconnecting…")
                    Button("Choose another rower", role: .destructive) {
                        model.forgetPi()
                        dismiss()
                    }
                    .frame(minHeight: 48)
                }
            }
            .navigationTitle("App settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var statusText: String {
        if let problem = heartRate.problem { return problem }
        guard let source = heartRate.activeSource else {
            return model.workoutState.isRunning ? "Waiting for heart rate" : "Starts with your row"
        }
        let name = source == .watch ? "Apple Watch" : "AirPods"
        return heartRate.lastBPM.map { "\($0) bpm from \(name)" } ?? name
    }
}
