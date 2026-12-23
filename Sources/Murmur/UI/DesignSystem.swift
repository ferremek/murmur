import SwiftUI

public enum MurmurTheme {
    // Core Obsidian Surfaces
    public static let obsidian = Color(red: 0.055, green: 0.058, blue: 0.072)
    public static let surface = Color(red: 0.09, green: 0.095, blue: 0.115)
    public static let elevated = Color(red: 0.13, green: 0.138, blue: 0.165)
    public static let hairline = Color.white.opacity(0.10)
    public static let hairlineBright = Color.white.opacity(0.18)

    // Accents
    public static let coral = Color(red: 1.0, green: 0.36, blue: 0.24)
    public static let amber = Color(red: 1.0, green: 0.62, blue: 0.32)
    public static let indigo = Color(red: 0.50, green: 0.55, blue: 1.0)
    public static let violet = Color(red: 0.68, green: 0.52, blue: 1.0)
    public static let emerald = Color(red: 0.20, green: 0.84, blue: 0.58)
    public static let danger = Color(red: 0.98, green: 0.32, blue: 0.36)

    // Gradients
    public static let voiceGradient = LinearGradient(
        colors: [coral, amber],
        startPoint: .bottom,
        endPoint: .top
    )

    public static let handsFreeGradient = LinearGradient(
        colors: [indigo, violet],
        startPoint: .bottom,
        endPoint: .top
    )

    public static let brandGradient = LinearGradient(
        colors: [coral, Color(red: 1.0, green: 0.52, blue: 0.34), violet],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Crisp brand glyph: minimal 5-bar symmetrical soundwave mark.
public struct MurmurMark: View {
    public var size: CGFloat = 18
    public var gradient: LinearGradient = MurmurTheme.voiceGradient

    private let heights: [CGFloat] = [0.42, 0.78, 1.0, 0.72, 0.38]

    public init(size: CGFloat = 18, gradient: LinearGradient = MurmurTheme.voiceGradient) {
        self.size = size
        self.gradient = gradient
    }

    public var body: some View {
        HStack(spacing: max(1.5, size * 0.11)) {
            ForEach(0..<heights.count, id: \.self) { idx in
                Capsule()
                    .fill(gradient)
                    .frame(width: max(2, size * 0.13), height: size * heights[idx])
            }
        }
        .frame(height: size)
    }
}

/// Sleek keyboard keycap badge (e.g. `fn`, `⌘C`, `esc`).
public struct KeycapBadge: View {
    public let label: String

    public init(_ label: String) {
        self.label = label
    }

    public var body: some View {
        Text(label)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.78))
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.09))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                    )
            )
    }
}
