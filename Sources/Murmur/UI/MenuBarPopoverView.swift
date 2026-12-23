import SwiftUI

/// Detached floating top-bar card ("top bar thingy") with live stats, on-device status,
/// hands-free toggle, engine picker, and 1-click copy recent history.
public struct MenuBarPopoverView: View {
    @ObservedObject var controller: MurmurController
    @ObservedObject var settings: MurmurSettings
    @ObservedObject var history: HistoryStore
    @ObservedObject var permissions: PermissionsManager

    public let onOpenDashboard: () -> Void
    public let onOpenSettings: () -> Void
    public let onQuit: () -> Void

    @State private var copiedID: UUID?

    public init(
        controller: MurmurController,
        settings: MurmurSettings,
        history: HistoryStore,
        permissions: PermissionsManager,
        onOpenDashboard: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.controller = controller
        self.settings = settings
        self.history = history
        self.permissions = permissions
        self.onOpenDashboard = onOpenDashboard
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
    }

    public var body: some View {
        let stats = history.stats

        VStack(alignment: .leading, spacing: 13) {
            // Header
            HStack(spacing: 10) {
                MurmurMark(size: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Murmur")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text(statusSubtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.52))
                }

                Spacer()

                statusBadge
            }

            // Compact Live Metrics Strip
            HStack(spacing: 0) {
                miniMetric(label: "TODAY", value: "\(stats.wordsToday)w")
                Divider().frame(height: 20).overlay(MurmurTheme.hairline)
                miniMetric(label: "LATENCY", value: stats.averageLatencyMs == 0 ? "—" : "\(stats.averageLatencyMs)ms")
                Divider().frame(height: 20).overlay(MurmurTheme.hairline)
                miniMetric(label: "PRIVACY", value: settings.engine.isOnDevice ? "Local" : "Cloud")
            }
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.04))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(MurmurTheme.hairline, lineWidth: 0.7))
            )

            // Permissions Alert (if missing Accessibility or Microphone)
            if !permissions.allCorePermissionsGranted {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(MurmurTheme.amber)
                            .font(.system(size: 12))
                        Text("Setup needed for global voice typing")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    }

                    HStack(spacing: 8) {
                        if !permissions.microphoneGranted {
                            Button("Allow Mic") {
                                Task { _ = await permissions.requestMicrophone() }
                            }
                            .buttonStyle(CompactActionButtonStyle(accent: MurmurTheme.coral))
                        }
                        if !permissions.accessibilityGranted {
                            Button("Allow Accessibility") {
                                permissions.promptAccessibility()
                            }
                            .buttonStyle(CompactActionButtonStyle(accent: MurmurTheme.amber))
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(MurmurTheme.amber.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(MurmurTheme.amber.opacity(0.28), lineWidth: 0.8)
                        )
                )
            }

            // Primary Hands-Free Action & Shortcut Hint
            Button {
                controller.toggleHandsFreeFromUI()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: controller.hudState.isListening ? "stop.circle.fill" : "mic.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(controller.hudState.isListening ? MurmurTheme.obsidian : .white)

                    Text(controller.hudState.isListening ? "Stop & Transcribe" : "Start Hands-Free Dictation")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(controller.hudState.isListening ? MurmurTheme.obsidian : .white)

                    Spacer()

                    KeycapBadge(controller.hudState.isListening ? settings.triggerKey.shortLabel : "\(settings.triggerKey.shortLabel) ×2")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            controller.hudState.isListening
                                ? AnyShapeStyle(Color.white)
                                : AnyShapeStyle(MurmurTheme.voiceGradient)
                        )
                )
            }
            .buttonStyle(.plain)

            // Quick Shortcut Guide
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    KeycapBadge("Hold \(settings.triggerKey.shortLabel)")
                    Text("Push-to-talk")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.56))
                }
                Spacer()
                HStack(spacing: 5) {
                    KeycapBadge("2× \(settings.triggerKey.shortLabel)")
                    Text("Hands-free")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.56))
                }
            }

            Divider().overlay(MurmurTheme.hairline)

            // Quick Engine Switcher
            HStack {
                Text("Engine")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))

                Spacer()

                Picker("", selection: $settings.engine) {
                    ForEach(TranscriptionEngineKind.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 205)
            }

            // Recent Transcriptions (1-click copy)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("RECENT")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.white.opacity(0.42))
                    Spacer()
                    if settings.polishProvider != .off {
                        HStack(spacing: 3) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9))
                            Text(settings.polishProvider.displayName)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(MurmurTheme.emerald.opacity(0.85))
                    }
                }

                if history.records.isEmpty {
                    Text("Hold \(settings.triggerKey.displayName) anywhere and start talking.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.vertical, 8)
                } else {
                    ForEach(history.records.prefix(3)) { item in
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(item.text, forType: .string)
                            copiedID = item.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                if copiedID == item.id { copiedID = nil }
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.text)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    HStack(spacing: 6) {
                                        if let app = item.targetAppName {
                                            Text(app)
                                        }
                                        Text("\(item.latencyMs)ms")
                                            .font(.system(size: 10, design: .monospaced))
                                        if item.wasPolished {
                                            Image(systemName: "sparkles")
                                                .font(.system(size: 9))
                                                .foregroundStyle(MurmurTheme.emerald)
                                        }
                                    }
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.42))
                                }

                                Spacer()

                                if copiedID == item.id {
                                    Text("Copied")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(MurmurTheme.emerald)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(MurmurTheme.emerald.opacity(0.15)))
                                } else {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.40))
                                        .padding(.top, 2)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.045))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider().overlay(MurmurTheme.hairline)

            // Footer Navigation
            HStack(spacing: 8) {
                Button {
                    onOpenDashboard()
                } label: {
                    Label("Dashboard", systemImage: "rectangle.grid.2x2")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.86))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    onOpenSettings()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(.plain)

                Text("·")
                    .foregroundStyle(.white.opacity(0.25))

                Button("Quit") {
                    onQuit()
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 332)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(MurmurTheme.obsidian.opacity(0.97))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.20), Color.white.opacity(0.07)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
        .padding(12)
        .preferredColorScheme(.dark)
    }

    private func miniMetric(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.42))
        }
        .frame(maxWidth: .infinity)
    }

    private var statusSubtitle: String {
        switch controller.hudState {
        case .listeningHold: return "Listening…"
        case .listeningHandsFree: return "Hands-free active…"
        case .transcribing: return "Polishing…"
        default: return settings.engine.badge
        }
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(controller.hudState.isListening ? MurmurTheme.coral : MurmurTheme.emerald)
                .frame(width: 6.5, height: 6.5)
            Text(controller.hudState.isListening ? "Live" : "Ready")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.82))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

private struct CompactActionButtonStyle: ButtonStyle {
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(MurmurTheme.obsidian)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(accent.opacity(configuration.isPressed ? 0.75 : 1.0)))
    }
}
