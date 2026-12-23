import SwiftUI

/// Sleek 3-step YC startup onboarding experience with live auto-updating permission checks
/// and an interactive Fn hold / double-tap test box.
public struct OnboardingView: View {
    @ObservedObject var controller: MurmurController
    @ObservedObject var settings: MurmurSettings
    @ObservedObject var permissions: PermissionsManager

    public let onComplete: () -> Void

    @State private var step: Int = 0
    @State private var testText: String = ""

    public init(
        controller: MurmurController,
        settings: MurmurSettings,
        permissions: PermissionsManager,
        onComplete: @escaping () -> Void
    ) {
        self.controller = controller
        self.settings = settings
        self.permissions = permissions
        self.onComplete = onComplete
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Subtle top step dots
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { idx in
                    Capsule()
                        .fill(idx == step ? MurmurTheme.coral : Color.white.opacity(0.16))
                        .frame(width: idx == step ? 28 : 8, height: 5)
                        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: step)
                }
            }
            .padding(.top, 28)

            Spacer()

            Group {
                if step == 0 {
                    welcomeStep
                } else if step == 1 {
                    permissionsStep
                } else {
                    tryItStep
                }
            }
            .frame(maxWidth: 520)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))

            Spacer()

            // Footer navigation
            HStack {
                if step > 0 {
                    Button("Back") {
                        withAnimation(.easeInOut(duration: 0.2)) { step -= 1 }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .buttonStyle(.plain)
                }

                Spacer()

                if step < 2 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { step += 1 }
                    } label: {
                        HStack(spacing: 6) {
                            Text(step == 0 ? "Get Started" : (permissions.allCorePermissionsGranted ? "Continue" : "Skip for now"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(MurmurTheme.obsidian)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        onComplete()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Launch Murmur")
                                .font(.system(size: 13.5, weight: .semibold))
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(MurmurTheme.voiceGradient))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 28)
        }
        .background(
            ZStack {
                MurmurTheme.obsidian
                RadialGradient(
                    colors: [MurmurTheme.coral.opacity(0.14), .clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 420
                )
            }
        )
    }

    private var welcomeStep: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(MurmurTheme.coral.opacity(0.14))
                    .frame(width: 86, height: 86)
                MurmurMark(size: 36)
            }

            VStack(spacing: 8) {
                Text("Welcome to Murmur")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)

                Text("Instant, on-device voice typing for macOS. Lives quietly in your top menu bar and works in every app.")
                    .font(.system(size: 14.5))
                    .foregroundStyle(.white.opacity(0.62))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }

            VStack(spacing: 10) {
                featureRow(icon: "hand.tap.fill", color: MurmurTheme.coral, title: "Hold Fn to talk", subtitle: "Release and your words appear right at your cursor.")
                featureRow(icon: "lock.open.fill", color: MurmurTheme.indigo, title: "Double-tap Fn for hands-free", subtitle: "Speak freely without holding any key. Tap Fn again when done.")
                featureRow(icon: "doc.on.doc.fill", color: MurmurTheme.emerald, title: "Smart no-input pop-up", subtitle: "If no text field is focused, a sleek pop-up lets you 1-click Copy.")
            }
            .padding(.top, 8)
        }
    }

    private var permissionsStep: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("Two quick macOS permissions")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                Text("Everything runs on-device by default — your audio never leaves your Mac.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.58))
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 12) {
                permissionCard(
                    icon: "mic.fill",
                    title: "Microphone Access",
                    description: "Required to capture your voice and animate the live waveform.",
                    granted: permissions.microphoneGranted
                ) {
                    Task { _ = await permissions.requestMicrophone() }
                }

                permissionCard(
                    icon: "accessibility",
                    title: "Accessibility Access",
                    description: "Required to detect the Fn key globally, inspect active text fields, and paste your text.",
                    granted: permissions.accessibilityGranted
                ) {
                    permissions.promptAccessibility()
                }
            }

            Text("Note: In System Settings → Keyboard, set \"Press 🌐 key to\" to \"Do Nothing\" for the cleanest Fn experience.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.46))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
    }

    private var tryItStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Give it a whirl")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                Text("Click the box below, hold \(settings.triggerKey.displayName), and speak — or double-tap \(settings.triggerKey.shortLabel) for hands-free.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
            }

            TextEditor(text: $testText)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .scrollContentBackground(.hidden)
                .padding(14)
                .frame(height: 130)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(MurmurTheme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(MurmurTheme.hairlineBright, lineWidth: 1)
                        )
                )
                .overlay(alignment: .topLeading) {
                    if testText.isEmpty {
                        Text("Click here, hold Fn, and say \"Hello Murmur\"…")
                            .font(.system(size: 14.5))
                            .foregroundStyle(.white.opacity(0.28))
                            .padding(18)
                            .allowsHitTesting(false)
                    }
                }

            HStack(spacing: 14) {
                HStack(spacing: 6) {
                    KeycapBadge("Hold \(settings.triggerKey.shortLabel)")
                    Text("Push-to-talk")
                }
                Text("·").foregroundStyle(.white.opacity(0.25))
                HStack(spacing: 6) {
                    KeycapBadge("2× \(settings.triggerKey.shortLabel)")
                    Text("Hands-free")
                }
                Text("·").foregroundStyle(.white.opacity(0.25))
                HStack(spacing: 6) {
                    KeycapBadge("esc")
                    Text("Cancel")
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    private func featureRow(icon: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(color.opacity(0.14)))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(MurmurTheme.surface)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(MurmurTheme.hairline, lineWidth: 1))
        )
    }

    private func permissionCard(
        icon: String,
        title: String,
        description: String,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(granted ? MurmurTheme.emerald : MurmurTheme.amber)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill((granted ? MurmurTheme.emerald : MurmurTheme.amber).opacity(0.14)))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer()

            if granted {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Granted")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MurmurTheme.emerald)
            } else {
                Button("Enable", action: action)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(MurmurTheme.obsidian)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white))
                    .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(MurmurTheme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(granted ? MurmurTheme.emerald.opacity(0.35) : MurmurTheme.hairlineBright, lineWidth: 1)
                )
        )
    }
}
