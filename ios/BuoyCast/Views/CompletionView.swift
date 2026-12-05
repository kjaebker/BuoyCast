import SwiftUI

/// After a row: the summary, a chart, where the workout went (export,
/// Strava), and Done.
struct CompletionView: View {
    @EnvironmentObject private var model: AppModel
    @State private var workout: WorkoutRecord?
    @State private var strokes: [StrokeRecord] = []
    @State private var strava: StravaStatus?
    @State private var exportInfo: ExportInfo?
    @State private var includeHR = true
    @State private var upload: UploadState = .idle
    @State private var finishing = false

    enum UploadState: Equatable { case idle, uploading, done, failed(String) }

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ZStack {
            Background(paused: false)
            GeometryReader { geo in
                // iPad landscape: two columns that fill the screen.
                let wide = sizeClass == .regular && geo.size.width > geo.size.height * 1.2
                VStack(spacing: 14) {
                    if wide {
                        wideContent(height: geo.size.height)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                heading
                                if let w = workout {
                                    WorkoutStatsGrid(workout: w)
                                    if strokes.count > 1 { StrokesChart(strokes: strokes) }
                                    destinations(w)
                                } else {
                                    loading
                                }
                            }
                            .padding(.bottom, 12)
                        }
                        .scrollIndicators(.hidden)
                    }
                    buttons
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .frame(maxWidth: wide ? .infinity : 720)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func wideContent(height: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    heading
                    if let w = workout { WorkoutStatsGrid(workout: w) } else { loading }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let w = workout {
                        if strokes.count > 1 {
                            StrokesChart(strokes: strokes, height: max(height * 0.5, 180))
                        }
                        destinations(w)
                    }
                }
                .padding(.top, 12)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow("Session complete", tint: Theme.green)
            Text("Strong finish.")
                .font(.system(size: 38, weight: .heavy, design: .rounded))
            Text(strava?.connected == true
                 ? "Your workout is saved and ready for Strava whenever you are."
                 : "Your workout is saved.")
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.top, 12)
    }

    private var loading: some View {
        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
    }

    @ViewBuilder
    private func destinations(_ w: WorkoutRecord) -> some View {
        if let info = exportInfo, info.configured { exportRow(w, info) }
        if strava?.connected == true { stravaSection(w) }
    }

    @ViewBuilder
    private var buttons: some View {
        if strava?.connected == true, upload == .idle, workout?.stravaUploadStatus != "UPLOADED" {
            HStack(spacing: 12) {
                Button("Skip Strava") { finish(skip: true) }
                    .font(.headline)
                    .frame(minWidth: 130, minHeight: 72)
                    .buttonStyle(FilledButton(fill: Theme.card, text: Theme.mutedForeground))
                BigButton(title: "Done", systemImage: "checkmark", fill: Theme.muted,
                          text: Theme.foreground, busy: finishing) { finish(skip: false) }
            }
        } else {
            BigButton(title: "Done", systemImage: "checkmark", busy: finishing) { finish(skip: false) }
        }
    }

    private func exportRow(_ w: WorkoutRecord, _ info: ExportInfo) -> some View {
        let status = w.exportStatus
        let detail: String = switch status {
        case "SENT": "Delivered"
        case "FAILED": "Couldn't reach it. BuoyCast will keep retrying."
        case "PENDING" where !info.autoSend: "Auto-send is off. Send it from Workout history."
        case "PENDING", "SENDING": "Sending…"
        default: w.exportError ?? "Not sent"
        }
        return DestinationRow(icon: "paperplane.fill", title: "Export to \(info.targetHost)",
                              detail: w.exportError ?? detail, tint: .exportStatus(status)) {
            if StatusText.exportInFlight(status) && info.autoSend {
                ProgressView()
            } else {
                Pill(text: StatusText.export(status), tint: .exportStatus(status))
            }
        }
    }

    @ViewBuilder
    private func stravaSection(_ w: WorkoutRecord) -> some View {
        switch upload {
        case .done:
            DestinationRow(icon: "checkmark.seal.fill", title: "Uploaded to Strava",
                           detail: "It may take a minute to appear.", tint: Theme.primary) { EmptyView() }
        case .uploading:
            DestinationRow(icon: "arrow.up.circle.fill", title: "Uploading to Strava…",
                           detail: "Hang tight.", tint: Theme.teal) { ProgressView() }
        case .failed(let message):
            DestinationRow(icon: "exclamationmark.circle.fill", title: "Strava upload failed",
                           detail: message, tint: Theme.heart) {
                Button("Retry") { startUpload(w) }
                    .font(.headline)
                    .frame(minWidth: 80, minHeight: 48)
                    .buttonStyle(FilledButton(fill: Theme.heart.opacity(0.18), text: Theme.heart))
            }
        case .idle:
            if w.stravaUploadStatus == "UPLOADED" {
                DestinationRow(icon: "checkmark.seal.fill", title: "Uploaded to Strava",
                               detail: "", tint: Theme.primary) { EmptyView() }
            } else {
                VStack(spacing: 12) {
                    Toggle(isOn: $includeHR) {
                        Label("Include heart rate", systemImage: "heart.fill").font(.headline)
                    }
                    .tint(Theme.primary)
                    .frame(minHeight: 48)
                    BigButton(title: "Upload to Strava", systemImage: "arrow.up.circle.fill") { startUpload(w) }
                }
                .padding(14)
                .background(Card(tint: Theme.primary))
            }
        }
    }

    private func load() async {
        guard let api = model.api else { return }
        async let latest = try? api.workouts(limit: 1)
        async let s = try? api.stravaStatus()
        async let e = try? api.exportInfo()
        async let settings = try? api.settings()
        workout = await latest?.first
        strava = await s
        exportInfo = await e
        if let settings = await settings { includeHR = settings.includeHrInStravaUpload }
        guard let w = workout else { return }
        strokes = (try? await api.strokes(w.id)) ?? []
        // Follow the export until it settles (about 40 s at most).
        if exportInfo?.configured == true, exportInfo?.autoSend == true {
            for _ in 0..<20 where StatusText.exportInFlight(workout?.exportStatus ?? "") {
                try? await Task.sleep(for: .seconds(2))
                if let fresh = try? await api.workout(w.id) { workout = fresh }
            }
        }
    }

    private func startUpload(_ w: WorkoutRecord) {
        guard let api = model.api else { return }
        upload = .uploading
        Task {
            do {
                try await api.uploadToStrava(w.id, includeHR: includeHR)
                for _ in 0..<60 {
                    try await Task.sleep(for: .seconds(2))
                    let fresh = try await api.workout(w.id)
                    if fresh.stravaUploadStatus == "UPLOADED" { upload = .done; return }
                    if fresh.stravaUploadStatus == "FAILED" {
                        upload = .failed(fresh.stravaError ?? "Upload failed")
                        return
                    }
                }
                upload = .failed("Strava didn't confirm the upload in time. Check Workout history.")
            } catch {
                upload = .failed(error.localizedDescription)
            }
        }
    }

    private func finish(skip: Bool) {
        finishing = true
        Task {
            if skip, let w = workout { await model.perform { try await $0.skipStrava(w.id) } }
            await model.finishSummary()
            finishing = false
        }
    }
}
