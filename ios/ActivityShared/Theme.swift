import SwiftUI

/// The dashboard's dark theme (dashboard/src/index.css, .dark), in sRGB.
enum Theme {
    static let background = Color(hex: 0x0E141D)
    static let card = Color(hex: 0x192028)
    static let muted = Color(hex: 0x232A32)
    static let foreground = Color(hex: 0xF5EDE4)
    static let mutedForeground = Color(hex: 0x9CA6B1)
    /// Orange: pace, primary actions.
    static let primary = Color(hex: 0xF3813F)
    /// Teal: stroke rate, connected states.
    static let teal = Color(hex: 0x1DBCB5)
    /// Red: heart rate, end.
    static let heart = Color(hex: 0xE94F50)
    static let gold = Color(hex: 0xE9B452)
    static let green = Color(hex: 0x87C47A)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
