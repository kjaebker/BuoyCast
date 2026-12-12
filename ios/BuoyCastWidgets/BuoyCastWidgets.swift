import ActivityKit
import SwiftUI
import WidgetKit

@main
struct BuoyCastWidgets: WidgetBundle {
    var body: some Widget {
        RowingLiveActivity()
    }
}

struct RowingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RowingActivityAttributes.self) { context in
            LockScreenView(state: context.state, rower: context.attributes.rowerName)
                .activityBackgroundTint(Theme.background)
                .activitySystemActionForegroundColor(Theme.foreground)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("PACE").font(.caption2.weight(.bold)).foregroundStyle(Theme.mutedForeground)
                        Text(Format.pace(s.paceSPer500m))
                            .font(.title.weight(.heavy)).monospacedDigit()
                            .foregroundStyle(Theme.primary)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(s.heartRateSourceLabel?.uppercased() ?? "HEART")
                            .font(.caption2.weight(.bold)).foregroundStyle(Theme.mutedForeground)
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill").font(.caption)
                            Text(Format.whole(s.heartRate)).monospacedDigit()
                        }
                        .font(.title.weight(.heavy))
                        .foregroundStyle(Theme.heart)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        ElapsedText(state: s).font(.title3.weight(.bold))
                        Spacer()
                        Text("\(Format.meters(s.distanceMeters)) m").font(.title3.weight(.bold))
                        Spacer()
                        Text("\(Format.whole(s.strokeRate)) spm")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Theme.teal)
                    }
                    .monospacedDigit()
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: s.isPaused ? "pause.fill" : "figure.rower")
                    Text(Format.pace(s.paceSPer500m)).monospacedDigit()
                }
                .foregroundStyle(Theme.primary)
            } compactTrailing: {
                HStack(spacing: 2) {
                    Image(systemName: "heart.fill").font(.caption2)
                    Text(Format.whole(s.heartRate)).monospacedDigit()
                }
                .foregroundStyle(Theme.heart)
            } minimal: {
                Image(systemName: s.isPaused ? "pause.fill" : "figure.rower")
                    .foregroundStyle(Theme.primary)
            }
            .keylineTint(Theme.primary)
        }
    }
}
