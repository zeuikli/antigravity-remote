import SwiftUI

/// Official Antigravity 2.0 pure OLED black & dark surface color tokens
/// matching antigravity.google.com and Antigravity Desktop.
enum AGYTheme {
    static let bg = Color.black                                             // #000000
    static let surface = Color(red: 0.067, green: 0.067, blue: 0.075)       // #111113
    static let elevated = Color(red: 0.102, green: 0.102, blue: 0.114)      // #1A1A1D
    static let pill = Color(red: 0.085, green: 0.085, blue: 0.095)          // #161618
    static let border = Color.white.opacity(0.11)
    static let borderSubtle = Color.white.opacity(0.07)
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.56, green: 0.56, blue: 0.58)    // #8E8E93
    static let textMuted = Color(red: 0.43, green: 0.43, blue: 0.45)        // #6E6E73
    static let onlineGreen = Color(red: 0.29, green: 0.87, blue: 0.50)      // #4ADE80
    static let diffAdd = Color(red: 0.29, green: 0.87, blue: 0.50)          // #4ADE80
    static let diffDel = Color(red: 0.97, green: 0.44, blue: 0.44)          // #F87171
    static let stopRed = Color(red: 0.90, green: 0.28, blue: 0.30)          // #E5484D
    static let accentBlue = Color(red: 0.31, green: 0.56, blue: 1.0)
}

/// Official colorful Antigravity "A" glyph mark
struct AntigravityLogoMark: View {
    var size: CGFloat = 22
    var body: some View {
        ZStack {
            Text("A")
                .font(.system(size: size, weight: .black, design: .rounded))
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color(red: 0.26, green: 0.52, blue: 0.96),
                            Color(red: 0.20, green: 0.78, blue: 0.88),
                            Color(red: 0.98, green: 0.74, blue: 0.18),
                            Color(red: 0.92, green: 0.26, blue: 0.21),
                        ],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    )
                )
        }
        .frame(width: size + 4, height: size + 4)
    }
}

/// Official Gemini 4-point colorful sparkle icon used in the model selector
struct GeminiSparkleIcon: View {
    var size: CGFloat = 14
    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.26, green: 0.56, blue: 1.0),
                        Color(red: 0.30, green: 0.82, blue: 0.75),
                        Color(red: 0.98, green: 0.75, blue: 0.20),
                        Color(red: 0.94, green: 0.33, blue: 0.31),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
    }
}

/// Official 4-dot activity indicator shown on running conversations
struct RunningDotsIndicator: View {
    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                Circle().fill(AGYTheme.textSecondary).frame(width: 4, height: 4)
                Circle().fill(AGYTheme.textMuted).frame(width: 4, height: 4)
            }
            HStack(spacing: 3) {
                Circle().fill(AGYTheme.textMuted).frame(width: 4, height: 4)
                Circle().fill(AGYTheme.textSecondary).frame(width: 4, height: 4)
            }
        }
    }
}

/// Profile avatar badge with blue highlight ring matching official top bar
struct ProfileAvatarBadge: View {
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: size, height: size)
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(.black)
        }
        .overlay(
            Circle().stroke(AGYTheme.accentBlue, lineWidth: 2)
        )
    }
}
