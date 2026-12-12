import SwiftUI

// Building blocks shared by the app's screens, in the dashboard's dark,
// athletic style: big rounded numbers, tinted cards, 64pt+ touch targets.

struct Background: View {
    let paused: Bool

    var body: some View {
        ZStack {
            Theme.background
            RadialGradient(colors: [(paused ? Theme.mutedForeground : Theme.primary).opacity(0.22), .clear],
                           center: .top, startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: paused)
    }
}

struct Card: View {
    var tint: Color? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Theme.card.opacity(0.9))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder((tint ?? Theme.mutedForeground).opacity(tint == nil ? 0.15 : 0.3), lineWidth: 1)
            )
    }
}

struct FilledButton: ButtonStyle {
    let fill: Color
    let text: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(text)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(fill))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// A big full-width action button (72pt tall).
struct BigButton: View {
    let title: String
    let systemImage: String
    var fill: Color = Theme.primary
    var text: Color = Theme.background
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(text) } else { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.title3.weight(.bold))
            .frame(maxWidth: .infinity, minHeight: 72)
        }
        .buttonStyle(FilledButton(fill: fill, text: text))
        .disabled(busy)
    }
}

/// A labelled stat: icon, caption, big value and unit.
struct StatTile: View {
    let label: String
    let value: String
    var unit: String? = nil
    var icon: String? = nil
    var tint: Color = Theme.foreground
    var size: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(label.uppercased()).tracking(1.5)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(tint == Theme.foreground ? Theme.mutedForeground : tint)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let unit { Text(unit).font(.subheadline).foregroundStyle(Theme.mutedForeground) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Card(tint: tint == Theme.foreground ? nil : tint))
    }
}

/// A small status capsule (connection, heart rate, upload state).
struct Pill: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = Theme.mutedForeground
    var active = true

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text).lineLimit(1)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(active ? tint : Theme.mutedForeground)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Capsule().fill(active ? tint.opacity(0.16) : Theme.card))
        .overlay(Capsule().strokeBorder((active ? tint : Theme.mutedForeground).opacity(0.3)))
    }
}

/// A round 48pt icon button for top bars.
struct CircleIconButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .background(Circle().fill(Theme.card))
        }
        .foregroundStyle(Theme.foreground)
        .accessibilityLabel(label)
    }
}

/// Section caption in the dashboard's tracked-caps style.
struct Eyebrow: View {
    let text: String
    var tint: Color = Theme.mutedForeground

    init(_ text: String, tint: Color = Theme.mutedForeground) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .tracking(2)
            .foregroundStyle(tint)
    }
}

extension Color {
    static func exportStatus(_ s: String) -> Color {
        switch s {
        case "SENT": Theme.teal
        case "FAILED", "REJECTED": Theme.heart
        case "PENDING", "SENDING": Theme.primary
        default: Theme.mutedForeground
        }
    }

    static func stravaStatus(_ s: String) -> Color {
        switch s {
        case "UPLOADED": Theme.primary
        case "FAILED": Theme.heart
        case "UPLOADING": Theme.teal
        default: Theme.mutedForeground
        }
    }
}
