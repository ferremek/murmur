import SwiftUI

public enum DashboardTab: String, CaseIterable, Identifiable {
    case home = "Overview"
    case history = "History"
    case dictionary = "Dictionary"
    case settings = "Settings"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .home: return "waveform.badge.mic"
        case .history: return "clock.arrow.circlepath"
        case .dictionary: return "text.book.closed"
        case .settings: return "slider.horizontal.3"
        }
    }
}

/// Companion Studio Dashboard — YC startup dark aesthetic with 100% On-Device Parakeet TDT v3 setup,
/// live playground, stats, Before/After Raw vs Polished history, custom vocabulary & snippets, and settings.
public struct DashboardView: View {
    @ObservedObject var controller: MurmurController
    @ObservedObject var settings: MurmurSettings
    @ObservedObject var history: HistoryStore
    @ObservedObject var permissions: PermissionsManager

    @Binding var selectedTab: DashboardTab

    @State private var sandboxText: String = ""
    @State private var searchQuery: String = ""
    @State private var newVocabWord: String = ""
    @State private var newSnippetTrigger: String = ""
    @State private var newSnippetExpansion: String = ""
    @State private var availableMics: [AudioInputDevice] = []
    @State private var copiedRecordID: UUID?
    @State private var expandedRawIDs: Set<UUID> = []

    public init(
        controller: MurmurController,
        settings: MurmurSettings,
        history: HistoryStore,
        permissions: PermissionsManager,
        selectedTab: Binding<DashboardTab>
    ) {
        self.controller = controller
        self.settings = settings
        self.history = history
        self.permissions = permissions
        self._selectedTab = selectedTab
    }

    public var body: some View {
        Group {
            if !settings.hasCompletedOnboarding {
                OnboardingView(
                    controller: controller,
                    settings: settings,
                    permissions: permissions
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        settings.hasCompletedOnboarding = true
                    }
                }
            } else {
                mainStudioLayout
            }
        }
        .frame(minWidth: 840, minHeight: 580)
        .background(MurmurTheme.obsidian)
        .preferredColorScheme(.dark)
        .onAppear {
            availableMics = AudioInputDevice.availableInputs()
            controller.refreshCapabilities()
        }
    }

    private var mainStudioLayout: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().overlay(MurmurTheme.hairline)
            contentArea
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Brand Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(MurmurTheme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(MurmurTheme.hairlineBright, lineWidth: 1)
                        )
                        .frame(width: 34, height: 34)
                    MurmurMark(size: 16)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Murmur")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text(settings.engine.isOnDevice ? "100% On-Device" : "Hybrid Cloud")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(settings.engine.isOnDevice ? MurmurTheme.emerald : MurmurTheme.indigo)
                }
            }
            .padding(.top, 8)
            .padding(.horizontal, 6)

            // Navigation Items
            VStack(spacing: 4) {
                ForEach(DashboardTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 13.5, weight: .medium))
                                .frame(width: 18)
                                .foregroundStyle(selectedTab == tab ? MurmurTheme.coral : .white.opacity(0.55))

                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: selectedTab == tab ? .semibold : .medium))
                                .foregroundStyle(selectedTab == tab ? .white : .white.opacity(0.68))

                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selectedTab == tab ? Color.white.opacity(0.08) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            // Bottom Hotkey & Privacy Card
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(permissions.allCorePermissionsGranted ? MurmurTheme.emerald : MurmurTheme.amber)
                        .frame(width: 7, height: 7)
                    Text(permissions.allCorePermissionsGranted ? "Active in Menu Bar" : "Permissions Needed")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        KeycapBadge("Hold \(settings.triggerKey.shortLabel)")
                        Text("Dictate")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    HStack(spacing: 6) {
                        KeycapBadge("2× \(settings.triggerKey.shortLabel)")
                        Text("Hands-free")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(MurmurTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(MurmurTheme.hairline, lineWidth: 1)
                    )
            )
        }
        .padding(14)
        .frame(width: 214)
        .background(Color(red: 0.045, green: 0.048, blue: 0.060))
    }

    // MARK: - Main Content Switcher

    @ViewBuilder
    private var contentArea: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                switch selectedTab {
                case .home:
                    homeTab
                case .history:
                    historyTab
                case .dictionary:
                    dictionaryTab
                case .settings:
                    settingsTab
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(MurmurTheme.obsidian)
    }

    // MARK: - Tab 1: Home / Overview

    private var homeTab: some View {
        let stats = history.stats

        return VStack(alignment: .leading, spacing: 20) {
            // Hero Header
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Speak at the speed of thought.")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Hold \(settings.triggerKey.displayName) anywhere on macOS — or double-tap for hands-free mode.")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.58))
                }
                Spacer()
                Button {
                    controller.toggleHandsFreeFromUI()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: controller.hudState.isListening ? "stop.fill" : "mic.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text(controller.hudState.isListening ? "Stop Recording" : "Dictate Now")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(MurmurTheme.voiceGradient))
                }
                .buttonStyle(.plain)
            }

            // Permission Health Banner (if anything missing)
            if !permissions.allCorePermissionsGranted {
                permissionChecklistCard
            }

            // Parakeet TDT v3 On-Device Accuracy Upgrade Card (when not yet active)
            if settings.engine != .parakeetLocal || !controller.parakeetState.isReady {
                parakeetUpgradeBanner
            }

            // Stats Grid
            HStack(spacing: 14) {
                statCard(
                    title: "WORDS DICTATED",
                    value: "\(stats.totalWords)",
                    footnote: "\(stats.wordsToday) today",
                    accent: MurmurTheme.coral
                )
                statCard(
                    title: "TIME SAVED",
                    value: formatMinutesSaved(stats.estimatedMinutesSaved),
                    footnote: "vs. 45 WPM typing",
                    accent: MurmurTheme.emerald
                )
                statCard(
                    title: "AVG LATENCY",
                    value: stats.averageLatencyMs == 0 ? "—" : "\(stats.averageLatencyMs)ms",
                    footnote: settings.engine.displayName,
                    accent: MurmurTheme.indigo
                )
            }

            // Interactive Try-It-Right-Now Sandbox
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Live Playground", systemImage: "sparkles")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Click inside, hold \(settings.triggerKey.shortLabel), and talk — or click outside to test the Copy Pop-up")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }

                TextEditor(text: $sandboxText)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.94))
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(height: 120)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(MurmurTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(MurmurTheme.hairlineBright, lineWidth: 1)
                            )
                    )
                    .overlay(alignment: .topLeading) {
                        if sandboxText.isEmpty {
                            Text("Click here, hold \(settings.triggerKey.displayName), and say something…")
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.28))
                                .padding(.horizontal, 17)
                                .padding(.vertical, 12)
                                .allowsHitTesting(false)
                        }
                    }

                HStack {
                    if !sandboxText.isEmpty {
                        Button("Clear") { sandboxText = "" }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                            .buttonStyle(.plain)
                    }
                    Spacer()
                    Text("Smart spacing & spoken commands (\"scratch that\", \"new line\") are active.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.38))
                }
            }
            .padding(16)
            .background(cardSurface)
        }
    }

    private var parakeetUpgradeBanner: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(MurmurTheme.emerald.opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: "cpu.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(MurmurTheme.emerald)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("Parakeet TDT v3 · Neural Engine")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                    Text("100% On-Device")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(MurmurTheme.emerald)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(MurmurTheme.emerald.opacity(0.16)))
                }

                switch controller.parakeetState {
                case .notInstalled:
                    Text("NVIDIA's #1 open-source speech model running locally on Apple Neural Engine (~150ms, 25 languages, custom hotwords).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.60))
                case .downloading(let progress, let detail):
                    VStack(alignment: .leading, spacing: 4) {
                        Text(detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.75))
                        ProgressView(value: progress)
                            .tint(MurmurTheme.emerald)
                            .frame(maxWidth: 300)
                    }
                case .loading:
                    Text("Warming up Parakeet TDT v3 on Apple Neural Engine…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.70))
                case .ready:
                    Text("Installed & ready locally on your Mac. Switch now for dramatically higher accuracy.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(MurmurTheme.emerald.opacity(0.9))
                case .failed(let msg):
                    Text(msg)
                        .font(.system(size: 11.5))
                        .foregroundStyle(MurmurTheme.danger)
                }
            }

            Spacer()

            switch controller.parakeetState {
            case .notInstalled, .failed:
                Button {
                    controller.downloadAndLoadParakeet()
                } label: {
                    Text("Install Local Model")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MurmurTheme.obsidian)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)

            case .ready:
                Button {
                    settings.engine = .parakeetLocal
                } label: {
                    Text("Activate")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MurmurTheme.obsidian)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(MurmurTheme.emerald))
                }
                .buttonStyle(.plain)

            case .downloading, .loading:
                ProgressView()
                    .scaleEffect(0.75)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(MurmurTheme.emerald.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(MurmurTheme.emerald.opacity(0.24), lineWidth: 1)
                )
        )
    }

    private var permissionChecklistCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(MurmurTheme.amber)
                Text("Permissions Required")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button("Refresh") { permissions.refresh() }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                permissionRow(
                    title: "Microphone",
                    detail: "Capture your voice locally",
                    granted: permissions.microphoneGranted
                ) {
                    Task { _ = await permissions.requestMicrophone() }
                }

                permissionRow(
                    title: "Accessibility",
                    detail: "Listen to Fn globally & auto-insert text",
                    granted: permissions.accessibilityGranted
                ) {
                    permissions.promptAccessibility()
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(MurmurTheme.amber.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(MurmurTheme.amber.opacity(0.28), lineWidth: 1)
                )
        )
    }

    private func permissionRow(title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(granted ? MurmurTheme.emerald : MurmurTheme.amber)
                        .font(.system(size: 12.5))
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.52))
            }
            Spacer()
            if !granted {
                Button("Grant", action: action)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(MurmurTheme.obsidian)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white))
                    .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(MurmurTheme.surface)
        )
    }

    private func statCard(title: String, value: String, footnote: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.45))

            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            HStack(spacing: 5) {
                Circle().fill(accent).frame(width: 6, height: 6)
                Text(footnote)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.52))
                    .lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface)
    }

    // MARK: - Tab 2: History (with Raw vs Polished Inspector)

    private var historyTab: some View {
        let filtered = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? history.records
            : history.records.filter {
                $0.text.localizedCaseInsensitiveContains(searchQuery) ||
                ($0.targetAppName?.localizedCaseInsensitiveContains(searchQuery) ?? false)
            }

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dictation History")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(history.records.count) transcripts stored locally on your Mac")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                if !history.records.isEmpty {
                    Button("Clear All") { history.clearAll() }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MurmurTheme.danger.opacity(0.85))
                        .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.4))
                TextField("Search transcripts or apps…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(cardSurface)

            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.system(size: 28))
                        .foregroundStyle(.white.opacity(0.25))
                    Text(history.records.isEmpty ? "No dictations yet" : "No matching transcripts")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text("Hold \(settings.triggerKey.displayName) to speak anywhere — every transcript appears here.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 52)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(filtered) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.text)
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(.white.opacity(0.94))
                                        .textSelection(.enabled)

                                    HStack(spacing: 8) {
                                        Text(item.timestamp.formatted(date: .abbreviated, time: .shortened))
                                        if let app = item.targetAppName {
                                            Text("· \(app)")
                                        }
                                        Text(item.insertedDirectly ? "· Inserted" : "· Pop-up")
                                            .foregroundStyle(item.insertedDirectly ? MurmurTheme.emerald : MurmurTheme.amber)
                                        Text("· \(item.latencyMs)ms")
                                            .font(.system(size: 11, design: .monospaced))

                                        if item.wasPolished, let raw = item.rawText, raw != item.text {
                                            Button {
                                                if expandedRawIDs.contains(item.id) {
                                                    expandedRawIDs.remove(item.id)
                                                } else {
                                                    expandedRawIDs.insert(item.id)
                                                }
                                            } label: {
                                                HStack(spacing: 3) {
                                                    Image(systemName: "sparkles")
                                                    Text(expandedRawIDs.contains(item.id) ? "Hide Raw" : "Polished")
                                                }
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(MurmurTheme.emerald)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(MurmurTheme.emerald.opacity(0.14)))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.45))
                                }

                                Spacer()

                                HStack(spacing: 6) {
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(item.text, forType: .string)
                                        copiedRecordID = item.id
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                            if copiedRecordID == item.id { copiedRecordID = nil }
                                        }
                                    } label: {
                                        Image(systemName: copiedRecordID == item.id ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 12))
                                            .foregroundStyle(copiedRecordID == item.id ? MurmurTheme.emerald : .white.opacity(0.65))
                                            .frame(width: 28, height: 28)
                                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        history.delete(item)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.white.opacity(0.42))
                                            .frame(width: 28, height: 28)
                                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.04)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if expandedRawIDs.contains(item.id), let raw = item.rawText {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("RAW TRANSCRIPT")
                                        .font(.system(size: 9, weight: .bold))
                                        .tracking(0.7)
                                        .foregroundStyle(.white.opacity(0.38))
                                    Text(raw)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.03)))
                            }
                        }
                        .padding(14)
                        .background(cardSurface)
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Dictionary & Snippets

    private var dictionaryTab: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Dictionary & Snippets")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Text("Boosts recognition inside Parakeet TDT v3 (decode-time hotwords), Apple Speech, and AI Polish.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.52))
            }

            // Custom Vocabulary
            VStack(alignment: .leading, spacing: 12) {
                Text("Custom Vocabulary")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                HStack(spacing: 8) {
                    TextField("Add word or term (e.g. Y Combinator, Supabase, Ghostty, UX)…", text: $newVocabWord)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
                        .onSubmit { addVocabWord() }

                    Button("Add") { addVocabWord() }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(MurmurTheme.obsidian)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white))
                        .buttonStyle(.plain)
                }

                FlowTagLayout(spacing: 8) {
                    ForEach(settings.customVocabulary, id: \.self) { word in
                        HStack(spacing: 6) {
                            Text(word)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                            Button {
                                settings.customVocabulary.removeAll { $0 == word }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.07))
                                .overlay(Capsule().strokeBorder(MurmurTheme.hairline, lineWidth: 0.8))
                        )
                    }
                }
            }
            .padding(16)
            .background(cardSurface)

            // Voice Snippets
            VStack(alignment: .leading, spacing: 12) {
                Text("Voice Snippets")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Say a trigger phrase and Murmur automatically expands it.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))

                HStack(spacing: 8) {
                    TextField("When I say… (e.g. my email)", text: $newSnippetTrigger)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                    Image(systemName: "arrow.right")
                        .foregroundStyle(.white.opacity(0.35))

                    TextField("Insert… (e.g. founder@startup.com)", text: $newSnippetExpansion)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))

                    Button("Add") { addSnippet() }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MurmurTheme.obsidian)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white))
                        .buttonStyle(.plain)
                }

                ForEach(settings.snippets) { snippet in
                    HStack {
                        Text(snippet.trigger)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(MurmurTheme.amber)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.35))
                        Text(snippet.expansion)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Button {
                            settings.snippets.removeAll { $0.id == snippet.id }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.4))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                }
            }
            .padding(16)
            .background(cardSurface)
        }
    }

    // MARK: - Tab 4: Settings

    private var settingsTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Settings")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Text("Configure on-device neural engines, local AI polish, trigger key, and dictation intelligence.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.52))
            }

            // 1. Speech-to-Text Engine Selector Card
            VStack(alignment: .leading, spacing: 12) {
                Text("Speech-to-Text Engine")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                ForEach(TranscriptionEngineKind.allCases) { kind in
                    Button {
                        settings.engine = kind
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: settings.engine == kind ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(settings.engine == kind ? MurmurTheme.coral : .white.opacity(0.35))
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(kind.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text(kind.badge)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(kind.isOnDevice ? MurmurTheme.emerald : MurmurTheme.indigo)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill((kind.isOnDevice ? MurmurTheme.emerald : MurmurTheme.indigo).opacity(0.14)))
                                }
                                Text(kind.subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.white.opacity(0.52))
                            }
                            Spacer()
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(settings.engine == kind ? Color.white.opacity(0.07) : Color.white.opacity(0.025))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(settings.engine == kind ? MurmurTheme.coral.opacity(0.45) : MurmurTheme.hairline, lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Engine-specific setup controls
                if settings.engine == .parakeetLocal {
                    HStack {
                        switch controller.parakeetState {
                        case .ready:
                            Label("Parakeet TDT v3 loaded & warm on Apple Neural Engine", systemImage: "checkmark.seal.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(MurmurTheme.emerald)
                        case .notInstalled, .failed:
                            Text("Download Parakeet TDT v3 once (~450 MB). Falls back to Apple Dictation until ready.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.62))
                            Spacer()
                            Button("Download & Load") {
                                controller.downloadAndLoadParakeet()
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(MurmurTheme.obsidian)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white))
                            .buttonStyle(.plain)
                        case .downloading(let progress, let detail):
                            ProgressView(value: progress).frame(width: 130)
                            Text(detail)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.75))
                        case .loading:
                            ProgressView().scaleEffect(0.7)
                            Text("Loading Parakeet into Neural Engine…")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .padding(.top, 4)
                }

                if settings.engine == .appleNeural {
                    HStack {
                        switch controller.neuralAssetState {
                        case .ready:
                            Label("Apple Neural Speech model installed on this Mac", systemImage: "checkmark.seal.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(MurmurTheme.emerald)
                        case .notInstalled:
                            Text("Neural model not yet downloaded (auto-falls back to On-Device Dictation until installed).")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.62))
                            Spacer()
                            Button("Download Model") {
                                controller.downloadNeuralAsset()
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(MurmurTheme.obsidian)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white))
                            .buttonStyle(.plain)
                        case .downloading(let progress):
                            ProgressView(value: progress).frame(width: 140)
                            Text("Downloading \(Int(progress * 100))%…")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.75))
                        case .unsupported:
                            Text("Not available for this locale; Murmur will automatically use On-Device Dictation.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .padding(.top, 4)
                }

                if settings.engine == .groqWhisper {
                    apiKeyField(label: "Groq API Key", placeholder: "gsk_…", text: $settings.groqAPIKey)
                }

                if settings.engine == .openAI {
                    apiKeyField(label: "OpenAI API Key", placeholder: "sk-…", text: $settings.openAIAPIKey)
                    HStack {
                        Text("Model")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer()
                        Picker("", selection: $settings.openAIModel) {
                            Text("gpt-4o-transcribe (Best)").tag("gpt-4o-transcribe")
                            Text("gpt-4o-mini-transcribe (Fastest)").tag("gpt-4o-mini-transcribe")
                            Text("whisper-1").tag("whisper-1")
                        }
                        .labelsHidden()
                        .frame(width: 220)
                    }
                }

                if settings.engine == .customEndpoint {
                    VStack(spacing: 8) {
                        labeledInput(label: "Endpoint URL", placeholder: "http://127.0.0.1:8080/v1/audio/transcriptions", text: $settings.customEndpointURL)
                        labeledInput(label: "Model Name", placeholder: "whisper-1", text: $settings.customEndpointModel)
                        apiKeyField(label: "Bearer Token (optional)", placeholder: "Optional", text: $settings.customEndpointAPIKey)
                    }
                }
            }
            .padding(16)
            .background(cardSurface)

            // 2. Smart AI Polish Engine (Fixes False Starts, Self-Corrections & Context)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "sparkles")
                        .foregroundStyle(MurmurTheme.emerald)
                    Text("Smart Polish Pass (False-Start & Grammar Cleanup)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("Cleans self-corrections (\"give come up with\" → \"come up with\"), splits run-ons, and formats using your active app & window title.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.52))

                Picker("Polish Provider", selection: $settings.polishProvider) {
                    ForEach(AIPolishProvider.allCases) { p in
                        Text("\(p.displayName)  (\(p.badge))").tag(p)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                if settings.polishProvider == .appleIntelligence {
                    switch controller.appleIntelligenceStatus {
                    case .available:
                        Label("Apple Intelligence FoundationModels ready on-device", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(MurmurTheme.emerald)
                    case .notEnabled:
                        Label("Enable Apple Intelligence in System Settings → Apple Intelligence & Siri to activate on-device polish.", systemImage: "info.circle")
                            .font(.system(size: 11.5))
                            .foregroundStyle(MurmurTheme.amber)
                    case .unavailable(let reason):
                        Text(reason)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }

                if settings.polishProvider == .localLLM {
                    VStack(spacing: 8) {
                        labeledInput(label: "Local LLM URL", placeholder: "http://127.0.0.1:11434/v1/chat/completions", text: $settings.localLLMURL)
                        labeledInput(label: "Model", placeholder: "qwen2.5:3b", text: $settings.localLLMModel)
                    }
                }

                if settings.polishProvider == .groq && settings.groqAPIKey.isEmpty {
                    apiKeyField(label: "Groq API Key", placeholder: "gsk_…", text: $settings.groqAPIKey)
                }

                if settings.polishProvider == .openAI && settings.openAIAPIKey.isEmpty {
                    apiKeyField(label: "OpenAI API Key", placeholder: "sk-…", text: $settings.openAIAPIKey)
                }
            }
            .padding(16)
            .background(cardSurface)

            // 3. Trigger, Language & Mic Card
            VStack(alignment: .leading, spacing: 14) {
                Text("Controls & Audio")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Trigger Key")
                            .font(.system(size: 13, weight: .medium))
                        Text("Hold to talk, double-tap for hands-free")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.48))
                    }
                    Spacer()
                    Picker("", selection: $settings.triggerKey) {
                        ForEach(TriggerKeyKind.allCases) { key in
                            Text(key.displayName).tag(key)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                Divider().overlay(MurmurTheme.hairline)

                HStack {
                    Text("Language")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("", selection: $settings.localeIdentifier) {
                        ForEach(MurmurSettings.commonLocales, id: \.id) { loc in
                            Text(loc.name).tag(loc.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                Divider().overlay(MurmurTheme.hairline)

                HStack {
                    Text("Microphone")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("", selection: $settings.selectedAudioInputUID) {
                        Text("System Default").tag("")
                        ForEach(availableMics) { mic in
                            Text(mic.name).tag(mic.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                if settings.selectedAudioInputUID.isEmpty {
                    Divider().overlay(MurmurTheme.hairline)

                    Toggle(isOn: $settings.avoidBluetoothHeadsetMic) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Keep Bluetooth headphones in music quality")
                                .font(.system(size: 13, weight: .medium))
                            Text("Uses your Mac's built-in mic instead of the Bluetooth headset mic so audio never switches to call mode.")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.48))
                        }
                    }
                    .toggleStyle(.switch)
                }
            }
            .padding(16)
            .background(cardSurface)

            // 4. Behavior Toggles
            VStack(alignment: .leading, spacing: 12) {
                Text("Intelligence & Experience")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Toggle("Cursor-aware smart spacing (prevents glued sentences)", isOn: $settings.smartSpacing)
                Toggle("App & window-aware formatting (Code / Terminal / Chat / Writing)", isOn: $settings.appAwareFormatting)
                Toggle("Spoken commands (\"scratch that\", \"new line\", \"new paragraph\")", isOn: $settings.spokenCommandsEnabled)
                Toggle("Remove filler words & stutters (\"um\", \"uh\", \"the the\")", isOn: $settings.removeFillerWords)
                Toggle("Smart mid-sentence capitalization", isOn: $settings.smartCapitalization)
                Toggle("Restore original clipboard after pasting", isOn: $settings.restoreClipboardAfterPaste)
                Toggle("Subtle tactile sound cues", isOn: $settings.soundEffectsEnabled)
                Toggle("Launch Murmur at login", isOn: $settings.launchAtLogin)
            }
            .toggleStyle(.switch)
            .font(.system(size: 13))
            .padding(16)
            .background(cardSurface)
        }
    }

    // MARK: - Helpers

    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(MurmurTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(MurmurTheme.hairline, lineWidth: 1)
            )
    }

    private func apiKeyField(label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.7))
            Spacer()
            SecureField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(width: 260)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
        }
    }

    private func labeledInput(label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.7))
            Spacer()
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(width: 260)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
        }
    }

    private func addVocabWord() {
        let trimmed = newVocabWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !settings.customVocabulary.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            settings.customVocabulary.append(trimmed)
        }
        newVocabWord = ""
    }

    private func addSnippet() {
        let trigger = newSnippetTrigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let expansion = newSnippetExpansion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trigger.isEmpty, !expansion.isEmpty else { return }
        settings.snippets.append(VoiceSnippet(trigger: trigger, expansion: expansion))
        newSnippetTrigger = ""
        newSnippetExpansion = ""
    }

    private func formatMinutesSaved(_ minutes: Double) -> String {
        if minutes < 1 {
            return "\(Int(minutes * 60))s"
        } else if minutes < 60 {
            return String(format: "%.1fm", minutes)
        } else {
            return String(format: "%.1fh", minutes / 60.0)
        }
    }
}

/// Simple wrapping tag layout for Custom Vocabulary chips.
private struct FlowTagLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 500
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
