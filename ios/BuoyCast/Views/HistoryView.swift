import SwiftUI

/// Past workouts, newest first, 20 at a time.
struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var workouts: [WorkoutRecord] = []
    @State private var hasMore = true
    @State private var loading = false
    @State private var error: String?
    @State private var strava: StravaStatus?
    @State private var exportInfo: ExportInfo?

    static let pageSize = 20

    var body: some View {
        NavigationStack {
            List {
                if let error {
                    Text(error).foregroundStyle(Theme.heart).listRowBackground(Color.clear)
                }
                if workouts.isEmpty && !loading && error == nil {
                    ContentUnavailableView("No workouts yet", systemImage: "figure.rower",
                                           description: Text("Your rows show up here."))
                        .listRowBackground(Color.clear)
                }
                ForEach(workouts) { w in
                    NavigationLink(value: w.id) {
                        HistoryRow(workout: w, showStrava: strava?.connected == true,
                                   showExport: exportInfo?.configured == true)
                    }
                    .listRowBackground(Theme.card)
                }
                if hasMore && !workouts.isEmpty {
                    Button(loading ? "Loading…" : "Load more") { Task { await loadMore() } }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .disabled(loading)
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Workout history")
            .navigationDestination(for: String.self) { id in
                WorkoutDetailView(workoutID: id, strava: strava, exportInfo: exportInfo) { changed in
                    if let changed {
                        if let i = workouts.firstIndex(where: { $0.id == changed.id }) { workouts[i] = changed }
                    } else {
                        workouts.removeAll { $0.id == id }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .refreshable { await reload() }
            .task { await reload() }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.primary)
    }

    private func reload() async {
        guard let api = model.api else { return }
        async let s = try? api.stravaStatus()
        async let e = try? api.exportInfo()
        strava = await s
        exportInfo = await e
        workouts = []
        hasMore = true
        await loadMore()
    }

    private func loadMore() async {
        guard let api = model.api, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await api.workouts(limit: Self.pageSize, offset: workouts.count)
            workouts += page
            hasMore = page.count == Self.pageSize
            error = nil
        } catch {
            self.error = "Couldn't load workouts: \(error.localizedDescription)"
        }
    }
}

private struct HistoryRow: View {
    let workout: WorkoutRecord
    let showStrava: Bool
    let showExport: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(workout.startedAt.formatted(.dateTime.weekday(.abbreviated).month().day().hour().minute()))
                    .font(.headline)
                Spacer()
                if showStrava {
                    Pill(text: StatusText.strava(workout.stravaUploadStatus),
                         tint: .stravaStatus(workout.stravaUploadStatus))
                }
                if showExport {
                    Pill(text: StatusText.export(workout.exportStatus), tint: .exportStatus(workout.exportStatus))
                }
            }
            HStack(spacing: 16) {
                Label("\(Format.meters(workout.totalDistanceM)) m", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                Label(Format.time(workout.elapsedSeconds), systemImage: "stopwatch")
                Label(Format.pace(workout.avgPaceSPer500m), systemImage: "speedometer")
                    .foregroundStyle(Theme.primary)
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 64)
    }
}

/// One workout: stats, chart, export and Strava actions, delete.
struct WorkoutDetailView: View {
    let workoutID: String
    let strava: StravaStatus?
    let exportInfo: ExportInfo?
    /// The updated workout, or nil when it was deleted.
    let onChange: (WorkoutRecord?) -> Void

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var workout: WorkoutRecord?
    @State private var strokes: [StrokeRecord] = []
    @State private var busy = false
    @State private var confirmingDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let w = workout {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(w.startedAt.formatted(date: .complete, time: .omitted))
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                        Text("Started at \(w.startedAt.formatted(date: .omitted, time: .shortened))")
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    WorkoutStatsGrid(workout: w)
                    if strokes.count > 1 { StrokesChart(strokes: strokes) }
                    if let info = exportInfo, info.configured { exportRow(w, info) }
                    if strava?.connected == true { stravaRow(w) }
                    if let error = model.commandError {
                        Text(error).font(.footnote).foregroundStyle(Theme.heart)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .destructiveAction) {
                Button(role: .destructive) { confirmingDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Delete workout")
            }
        }
        .confirmationDialog("Delete this workout?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        } message: {
            Text("It's removed from BuoyCast. Copies already on Strava or your server stay there.")
        }
        .task { await load() }
    }

    private func exportRow(_ w: WorkoutRecord, _ info: ExportInfo) -> some View {
        let detail: String = if w.exportStatus == "SENT", let at = w.exportedAt {
            "Sent \(at.formatted(date: .abbreviated, time: .shortened))"
        } else {
            w.exportError ?? (w.exportStatus == "PENDING" && !info.autoSend ? "Auto-send is off" : StatusText.export(w.exportStatus))
        }
        return DestinationRow(icon: "paperplane.fill", title: "Export to \(info.targetHost)", detail: detail,
                              tint: .exportStatus(w.exportStatus)) {
            Button(w.exportStatus == "SENT" ? "Resend" : "Send") { act { try await $0.export(w.id) } }
                .font(.headline)
                .frame(minWidth: 84, minHeight: 48)
                .buttonStyle(FilledButton(fill: Theme.muted, text: Theme.foreground))
                .disabled(busy || w.exportStatus == "SENDING")
        }
    }

    private func stravaRow(_ w: WorkoutRecord) -> some View {
        DestinationRow(icon: "arrow.up.circle.fill", title: "Strava",
                       detail: w.stravaError ?? StatusText.strava(w.stravaUploadStatus),
                       tint: .stravaStatus(w.stravaUploadStatus)) {
            if w.stravaUploadStatus != "UPLOADED" && w.stravaUploadStatus != "UPLOADING" {
                Button("Upload") {
                    act { api in
                        let s = try await api.settings()
                        try await api.uploadToStrava(w.id, includeHR: s.includeHrInStravaUpload)
                    }
                }
                .font(.headline)
                .frame(minWidth: 84, minHeight: 48)
                .buttonStyle(FilledButton(fill: Theme.primary, text: Theme.background))
                .disabled(busy)
            }
        }
    }

    private func load() async {
        guard let api = model.api else { return }
        workout = try? await api.workout(workoutID)
        strokes = (try? await api.strokes(workoutID)) ?? []
    }

    /// Runs an action, then follows the workout for a few seconds as it changes.
    private func act(_ action: @escaping (PiAPI) async throws -> Void) {
        busy = true
        Task {
            if await model.perform(action), let api = model.api {
                for _ in 0..<10 {
                    try? await Task.sleep(for: .seconds(2))
                    guard let fresh = try? await api.workout(workoutID) else { break }
                    workout = fresh
                    onChange(fresh)
                    if fresh.exportStatus != "SENDING" && fresh.stravaUploadStatus != "UPLOADING" { break }
                }
            }
            busy = false
        }
    }

    private func delete() {
        Task {
            if await model.perform({ try await $0.deleteWorkout(workoutID) }) {
                onChange(nil)
                model.workoutsChanged()
                dismiss()
            }
        }
    }
}
