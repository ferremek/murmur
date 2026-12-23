import SwiftUI

/// Ultra-minimal bottom black waveform bar + world-class No-Active-Input Copy Pop-up Card.
public struct FloatingPillView: View {
    @ObservedObject var controller: MurmurController
    @ObservedObject var settings: MurmurSettings

    @State private var editablePopupText: String = ""
    @State private var copiedFeedback = false

    public init(controller: MurmurController, settings: MurmurSettings) {
        self.controller = controller
        self.settings = settings
    }

    public var body: some View {
        VStack(spacing: 8) {
            Group {
                switch controller.hudState {
                case .idle:
                    EmptyView()

                case .listeningHold:
                    listeningHoldPill
                        .transition(.scale(scale: 0.86, anchor: .bottom).combined(with: .opacity))

                case .listeningHandsFree:
                    listeningHandsFreePill
                        .transition(.scale(scale: 0.88, anchor: .bottom).combined(with: .opacity))

                case .transcribing:
                    transcribingPill
                        .transition(.scale(scale: 0.90, anchor: .bottom).combined(with: .opacity))

                case .inserted(let wordCount):
                    insertedPill(wordCount: wordCount)
                        .transition(.scale(scale: 0.90, anchor: .bottom).combined(with: .opacity))

                case .noInputPopup(let text, let wordCount, let latencyMs, let wasPolished):
                    noInputPopupCard(
                        initialText: text,
                        wordCount: wordCount,
                        latencyMs: latencyMs,
                        wasPolished: wasPolished
                    )
                    .transition(.scale(scale: 0.94, anchor: .bottom).combined(with: .opacity))

                case .notice(let message, let isError):
                    noticePill(message: message, isError: isError)
                        .transition(.scale(scale: 0.92, anchor: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: controller.hudState)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: - Hold-to-Talk Pill (Ultra-Minimal Tiny Black Bar + Live 11-Bar Wave Only)

    private var compactWaveBars: [Float] {
        let all = controller.waveformBars
        guard all.count >= 11 else { return all }
        let start = (all.count - 11) / 2
        return Array(all[start..<(start + 11)])
    }

    private var listeningHoldPill: some View {
        VoiceWaveformView(
            bars: compactWaveBars,
            gradient: LinearGradient(
                colors: [.white.opacity(0.84), .white],
                startPoint: .bottom,
                endPoint: .top
            ),
            barWidth: 2.5,
            spacing: 2.3,
            maxHeight: 16
        )
        .padding(.horizontal, 13)
        .padding(.vertical, 5)
        .background(compactBlackBar)
    }

    // MARK: - Hands-Free Locked Pill (Double-Tap Fn)

    private var listeningHandsFreePill: some View {
        HStack(spacing: 8) {
            Button {
                controller.cancelFromUI()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help("Cancel (Esc)")

            VoiceWaveformView(
                bars: compactWaveBars,
                gradient: MurmurTheme.voiceGradient,
                barWidth: 2.5,
                spacing: 2.3,
                maxHeight: 16
            )

            Button {
                controller.stopAndTranscribeFromUI()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(MurmurTheme.obsidian)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.white))
            }
            .buttonStyle(.plain)
            .help("Finish & insert (or tap \(settings.triggerKey.displayName))")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(compactBlackBar)
    }

    // MARK: - Transcribing Pill

    private var transcribingPill: some View {
        TranscribingDotsView()
            .frame(height: 16)
            .padding(.horizontal, 18)
            .padding(.vertical, 5)
            .background(compactBlackBar)
    }

    // MARK: - Inserted Confirmation Pill

    private func insertedPill(wordCount: Int) -> some View {
        Image(systemName: "checkmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(MurmurTheme.emerald)
            .frame(height: 16)
            .padding(.horizontal, 16)
            .padding(.vertical, 5)
            .background(compactBlackBar)
    }

    private var compactBlackBar: some View {
        Capsule(style: .continuous)
            .fill(Color.black.opacity(0.95))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.48), radius: 10, y: 4)
    }

    // MARK: - Notice Pill

    private func noticePill(message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isError ? MurmurTheme.amber : MurmurTheme.emerald)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: 360)
        .background(pillBackground(accentGlow: (isError ? MurmurTheme.danger : MurmurTheme.emerald).opacity(0.22)))
    }

    // MARK: - No-Active-Input Floating Copy Pop-up Card (Inline Editable!)

    private func noInputPopupCard(
        initialText: String,
        wordCount: Int,
        latencyMs: Int,
        wasPolished: Bool
    ) -> some View {
        let currentWords = editablePopupText.split { $0.isWhitespace || $0.isNewline }.count

        return VStack(alignment: .leading, spacing: 11) {
            // Card Header
            HStack(spacing: 8) {
                MurmurMark(size: 13)

                Text("Murmur")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))

                Text("No active input")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.08)))

                if wasPolished {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9, weight: .bold))
                        Text("Polished")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(MurmurTheme.emerald)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(MurmurTheme.emerald.opacity(0.14)))
                }

                Spacer()

                Text("\(latencyMs)ms")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.42))

                Button {
                    controller.dismissHUD()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 21, height: 21)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Dismiss (Esc)")
            }

            // Inline Editable Transcribed Text Body
            TextEditor(text: $editablePopupText)
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.96))
                .scrollContentBackground(.hidden)
                .padding(9)
                .frame(minHeight: 54, maxHeight: 132)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.white.opacity(0.055))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.8)
                        )
                )

            // Footer Actions
            HStack(spacing: 10) {
                Text(currentWords == 1 ? "1 word" : "\(currentWords) words")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.44))

                Spacer()

                Button {
                    controller.dismissHUD()
                } label: {
                    Text("Dismiss")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.66))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)

                Button {
                    copiedFeedback = true
                    controller.copyPopupTextAndDismiss(editablePopupText)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copiedFeedback ? "Copied" : "Copy")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(MurmurTheme.obsidian)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 6.5)
                    .background(Capsule().fill(Color.white))
                    .shadow(color: .white.opacity(0.18), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("c", modifiers: [.command])
            }
        }
        .padding(14)
        .frame(width: 400)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(MurmurTheme.obsidian.opacity(0.96))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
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
        .shadow(color: .black.opacity(0.55), radius: 26, y: 12)
        .onAppear {
            editablePopupText = initialText
            copiedFeedback = false
        }
        .onChange(of: initialText) { _, newValue in
            editablePopupText = newValue
            copiedFeedback = false
        }
    }

    // MARK: - Shared Obsidian Pill Shell

    private func pillBackground(accentGlow: Color) -> some View {
        Capsule(style: .continuous)
            .fill(MurmurTheme.obsidian.opacity(0.95))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.07)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: accentGlow, radius: 16, y: 2)
            .shadow(color: .black.opacity(0.50), radius: 16, y: 8)
    }
}

/// Real-time audio-reactive vertical capsule waveform driven by FFT sub-band energies.
public struct VoiceWaveformView: View {
    public let bars: [Float]
    public let gradient: LinearGradient
    public var barWidth: CGFloat = 2.5
    public var spacing: CGFloat = 2.3
    public var maxHeight: CGFloat = 16

    public var body: some View {
        HStack(alignment: .center, spacing: spacing) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, value in
                let clamped = CGFloat(max(0.15, min(1.0, value)))
                let barHeight = max(3, clamped * maxHeight)
                Capsule(style: .continuous)
                    .fill(gradient)
                    .opacity(0.55 + Double(clamped) * 0.45)
                    .frame(width: barWidth, height: barHeight)
            }
        }
        .animation(.easeOut(duration: 0.05), value: bars)
        .frame(height: maxHeight)
    }
}

/// Silky 3-dot wave animation when finalization exceeds 150ms.
private struct TranscribingDotsView: View {
    @State private var animate = false

    var body: some View {
        HStack(spacing: 3.5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 4, height: 4)
                    .scaleEffect(animate ? 1.15 : 0.65)
                    .opacity(animate ? 1.0 : 0.35)
                    .animation(
                        .easeInOut(duration: 0.4)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.12),
                        value: animate
                    )
            }
        }
        .onAppear { animate = true }
    }
}
