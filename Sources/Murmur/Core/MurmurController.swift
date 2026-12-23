import Cocoa
import Combine
import AVFoundation

/// Central @MainActor orchestrator connecting HotkeyMonitor, AudioCaptureEngine,
/// 100% On-Device Transcription engines (Parakeet TDT v3 Neural Engine, Apple Neural Speech,
/// Apple Dictation) + optional Cloud/Custom engines, Window & Cursor Context, Smart Spacing,
/// AI Polish, FocusedInputDetector, TextInserter, and the Floating HUD.
@MainActor
public final class MurmurController: ObservableObject {
    public static let shared = MurmurController()

    @Published public var hudState: MurmurHUDState = .idle
    @Published public var waveformBars: [Float] = [Float](repeating: 0.06, count: AudioCaptureEngine.barCount)
    @Published public var audioLevel: Float = 0
    @Published public var livePreviewText: String = ""
    @Published public var recordingElapsed: TimeInterval = 0
    @Published public var neuralAssetState: AppleSpeechAssetState = .notInstalled
    @Published public var isDownloadingAsset: Bool = false
    @Published public var parakeetState: ParakeetModelState = .notInstalled
    @Published public var appleIntelligenceStatus: AppleIntelligenceStatus = .notEnabled

    public let settings = MurmurSettings.shared
    public let history = HistoryStore.shared
    public let permissions = PermissionsManager.shared

    private let hotkeyMonitor = HotkeyMonitor()
    private let audioEngine = AudioCaptureEngine()
    private let textInserter = TextInserter()
    private let postProcessor = TextPostProcessor()
    private let polishEngine = AIPolishEngine()
    private let cloudEngine = OpenAICompatibleEngine()
    private let parakeetEngine = ParakeetLocalEngine.shared

    private var activeSpeechSession: AppleSpeechStreamingSession?
    private var recordingStartTime: CFAbsoluteTime = 0
    private var peakAudioLevel: Float = 0
    private var recordingTimer: Timer?
    private var autoDismissTask: Task<Void, Never>?
    private var transcribingIndicatorTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var activeSessionID = UUID()

    // Tracks recent insertion into terminals/apps where AXValue isn't readable, so consecutive dictations get a clean space
    private var lastInsertionBundleID: String?
    private var lastInsertionTime: CFAbsoluteTime = 0

    public init() {
        setupBindings()
        appleIntelligenceStatus = AIPolishEngine.appleIntelligenceStatus()

        if parakeetEngine.isCachedOnDisk() {
            parakeetState = .loading
            Task {
                await preloadParakeetIfCached()
            }
        }

        Task {
            await refreshNeuralAssetStatus()
        }
    }

    public func startMonitoring() {
        hotkeyMonitor.triggerKey = settings.triggerKey
        hotkeyMonitor.onAction = { [weak self] action in
            self?.handleHotkeyAction(action)
        }
        hotkeyMonitor.onEscapePressed = { [weak self] in
            guard let self else { return }
            if self.hudState.isPopup || self.hudState.isVisible {
                self.dismissHUD()
            }
        }
        hotkeyMonitor.start()
    }

    public func stopMonitoring() {
        hotkeyMonitor.stop()
    }

    public func refreshCapabilities() {
        appleIntelligenceStatus = AIPolishEngine.appleIntelligenceStatus()
        permissions.refresh()
        Task { await refreshNeuralAssetStatus() }
    }

    public func refreshNeuralAssetStatus() async {
        neuralAssetState = await AppleSpeechAssetManager.checkNeuralAssetStatus(localeIdentifier: settings.localeIdentifier)
    }

    public func downloadNeuralAsset() {
        guard !isDownloadingAsset else { return }
        isDownloadingAsset = true
        neuralAssetState = .downloading(0.02)

        Task {
            do {
                try await AppleSpeechAssetManager.downloadNeuralAsset(localeIdentifier: settings.localeIdentifier) { [weak self] progress in
                    Task { @MainActor in
                        self?.neuralAssetState = .downloading(progress)
                    }
                }
                neuralAssetState = .ready
                isDownloadingAsset = false
            } catch {
                isDownloadingAsset = false
                neuralAssetState = .notInstalled
                showNotice("Model download failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    public func downloadAndLoadParakeet() {
        if case .downloading = parakeetState { return }
        if case .loading = parakeetState { return }
        parakeetState = .downloading(progress: 0.02, detail: "Starting Parakeet TDT v3 download…")

        Task {
            do {
                try await parakeetEngine.prepare { [weak self] fraction, detail in
                    Task { @MainActor in
                        self?.parakeetState = .downloading(progress: max(0.02, fraction), detail: detail)
                    }
                }
                parakeetState = .ready
                settings.engine = .parakeetLocal
            } catch {
                parakeetState = .failed(error.localizedDescription)
                showNotice("Parakeet setup failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    private func preloadParakeetIfCached() async {
        do {
            try await parakeetEngine.prepare { [weak self] fraction, detail in
                Task { @MainActor in
                    if fraction < 0.99 {
                        self?.parakeetState = .downloading(progress: fraction, detail: detail)
                    } else {
                        self?.parakeetState = .loading
                    }
                }
            }
            parakeetState = .ready
        } catch {
            parakeetState = .notInstalled
        }
    }

    // MARK: - User & UI Actions

    public func toggleHandsFreeFromUI() {
        switch hudState {
        case .listeningHandsFree, .listeningHold:
            hotkeyMonitor.reset()
            finishRecording()
        default:
            startRecording(handsFree: true)
        }
    }

    public func stopAndTranscribeFromUI() {
        hotkeyMonitor.reset()
        finishRecording()
    }

    public func cancelFromUI() {
        hotkeyMonitor.reset()
        cancelRecording()
    }

    public func copyPopupTextAndDismiss(_ text: String) {
        textInserter.copyToClipboard(text)
        SoundFeedback.shared.playSuccess(enabled: settings.soundEffectsEnabled)
        hudState = .notice(message: "Copied to clipboard", isError: false)
        scheduleAutoDismiss(after: 0.95)
    }

    public func dismissHUD() {
        autoDismissTask?.cancel()
        transcribingIndicatorTask?.cancel()
        hudState = .idle
        livePreviewText = ""
        waveformBars = [Float](repeating: 0.06, count: AudioCaptureEngine.barCount)
        audioLevel = 0
    }

    // MARK: - Hotkey Action Dispatch

    private func handleHotkeyAction(_ action: HotkeyStateMachine.Action) {
        switch action {
        case .startRecordingHold:
            startRecording(handsFree: false)
        case .lockHandsFree:
            transitionToHandsFree()
        case .finishRecording:
            finishRecording()
        case .cancelRecording:
            cancelRecording()
        }
    }

    // MARK: - Recording Lifecycle

    private func startRecording(handsFree: Bool) {
        autoDismissTask?.cancel()

        permissions.refresh()
        guard permissions.microphoneGranted else {
            hotkeyMonitor.reset()
            Task {
                let granted = await permissions.requestMicrophone()
                if !granted {
                    showNotice("Enable Microphone access in System Settings to dictate.", isError: true)
                }
            }
            return
        }

        if settings.engine == .groqWhisper && settings.groqAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            hotkeyMonitor.reset()
            showNotice("Add your Groq API key in Settings, or switch to an On-Device engine.", isError: true)
            return
        }
        if settings.engine == .openAI && settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            hotkeyMonitor.reset()
            showNotice("Add your OpenAI API key in Settings, or switch to an On-Device engine.", isError: true)
            return
        }

        let sessionID = UUID()
        activeSessionID = sessionID
        transcribingIndicatorTask?.cancel()
        recordingStartTime = CFAbsoluteTimeGetCurrent()
        peakAudioLevel = 0
        recordingElapsed = 0
        livePreviewText = ""
        waveformBars = [Float](repeating: 0.08, count: AudioCaptureEngine.barCount)
        hudState = handsFree ? .listeningHandsFree : .listeningHold

        if handsFree {
            SoundFeedback.shared.playLock(enabled: settings.soundEffectsEnabled)
        } else {
            SoundFeedback.shared.playStart(enabled: settings.soundEffectsEnabled)
        }

        startElapsedTimer()

        // If Parakeet is selected but still not installed/loaded, smoothly fall back to Apple On-Device Dictation
        let effectiveEngine: TranscriptionEngineKind = (settings.engine == .parakeetLocal && !parakeetState.isReady)
            ? .appleDictation
            : settings.engine

        let localeID = settings.localeIdentifier
        let vocabulary = settings.customVocabulary
        let deviceUID = settings.selectedAudioInputUID
        let avoidBluetoothHeadset = settings.avoidBluetoothHeadsetMic

        Task {
            var streamingSession: AppleSpeechStreamingSession?
            if effectiveEngine == .appleNeural || effectiveEngine == .appleDictation {
                do {
                    streamingSession = try await AppleSpeechStreamingSession.start(
                        preferNeuralTranscriber: effectiveEngine == .appleNeural,
                        localeIdentifier: localeID,
                        customVocabulary: vocabulary
                    ) { [weak self] partial in
                        Task { @MainActor in
                            guard let self, self.activeSessionID == sessionID, self.hudState.isListening else { return }
                            self.livePreviewText = partial
                        }
                    }
                } catch {
                    if self.activeSessionID == sessionID {
                        self.hotkeyMonitor.reset()
                        self.cancelRecording()
                        self.showNotice("Speech engine error: \(error.localizedDescription)", isError: true)
                    }
                    return
                }
            }

            guard self.activeSessionID == sessionID, self.hudState.isListening else {
                await streamingSession?.cancel()
                return
            }

            self.activeSpeechSession = streamingSession

            do {
                try self.audioEngine.start(
                    preferredDeviceUID: deviceUID,
                    avoidBluetoothHeadset: avoidBluetoothHeadset,
                    streamingFormat: streamingSession?.preferredAudioFormat,
                    onStreamBuffer: { [weak streamingSession] buffer in
                        streamingSession?.append(buffer: buffer)
                    },
                    onLevels: { [weak self] bars, level in
                        Task { @MainActor in
                            guard let self, self.activeSessionID == sessionID, self.hudState.isListening else { return }
                            self.waveformBars = bars
                            self.audioLevel = level
                            if level > self.peakAudioLevel {
                                self.peakAudioLevel = level
                            }
                        }
                    }
                )
            } catch {
                await streamingSession?.cancel()
                self.activeSpeechSession = nil
                self.hotkeyMonitor.reset()
                self.cancelRecording()
                self.showNotice("Microphone error: \(error.localizedDescription)", isError: true)
            }
        }
    }

    private func transitionToHandsFree() {
        guard hudState == .listeningHold || hudState == .idle else { return }
        if hudState == .idle {
            startRecording(handsFree: true)
            return
        }
        hudState = .listeningHandsFree
        SoundFeedback.shared.playLock(enabled: settings.soundEffectsEnabled)
    }

    private func cancelRecording() {
        let wasActive = hudState.isListening
        activeSessionID = UUID()
        stopElapsedTimer()
        _ = audioEngine.stopWithAudio()

        let session = activeSpeechSession
        activeSpeechSession = nil
        Task {
            await session?.cancel()
        }

        if wasActive {
            SoundFeedback.shared.playCancel(enabled: settings.soundEffectsEnabled)
        }
        dismissHUD()
    }

    private func finishRecording() {
        guard hudState.isListening else { return }

        let sessionID = activeSessionID
        stopElapsedTimer()

        let duration = max(0.1, CFAbsoluteTimeGetCurrent() - recordingStartTime)
        let finalizeStart = CFAbsoluteTimeGetCurrent()

        let capturedAudio = audioEngine.stopWithAudio()
        let speechSession = activeSpeechSession
        activeSpeechSession = nil

        // If user held Fn without speaking anything, vanish cleanly with zero transcribing blip
        let heardSpeech = !livePreviewText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || peakAudioLevel >= 0.14
        if !heardSpeech {
            Task { await speechSession?.cancel() }
            dismissHUD()
            return
        }

        SoundFeedback.shared.playStop(enabled: settings.soundEffectsEnabled)
        waveformBars = [Float](repeating: 0.12, count: AudioCaptureEngine.barCount)
        audioLevel = 0

        // Debounce the transcribing dots by 150ms so fast on-device finalizations
        // insert seamlessly without a jittery 1-frame transcribing blip
        transcribingIndicatorTask?.cancel()
        transcribingIndicatorTask = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, self.activeSessionID == sessionID else { return }
            if self.hudState.isListening {
                self.hudState = .transcribing
            }
        }

        // Capture rich app, window title, and cursor context right before transcribing/polishing
        let focus = FocusedInputDetector.detect()

        let effectiveEngine: TranscriptionEngineKind = (settings.engine == .parakeetLocal && !parakeetState.isReady)
            ? .appleDictation
            : settings.engine

        let removeFillers = settings.removeFillerWords
        let smartCaps = settings.smartCapitalization
        let spokenCommands = settings.spokenCommandsEnabled
        let snippets = settings.snippets
        let vocabulary = settings.customVocabulary
        let localeID = settings.localeIdentifier
        let polishProvider = settings.polishProvider
        let appAware = settings.appAwareFormatting
        let groqKey = settings.groqAPIKey
        let openAIKey = settings.openAIAPIKey
        let localLLMURL = settings.localLLMURL
        let localLLMModel = settings.localLLMModel

        Task {
            do {
                let rawText: String
                switch effectiveEngine {
                case .parakeetLocal:
                    rawText = try await parakeetEngine.transcribe(
                        samples16k: capturedAudio.samples16k,
                        customVocabulary: vocabulary
                    )

                case .appleNeural, .appleDictation:
                    if let speechSession {
                        rawText = try await speechSession.finish()
                    } else {
                        rawText = livePreviewText
                    }

                case .groqWhisper:
                    let lang = localeID.split(separator: "_").first.map(String.init)
                    let prompt = vocabulary.isEmpty ? nil : vocabulary.joined(separator: ", ")
                    let cfg = OpenAICompatibleEngine.Configuration(
                        endpointURL: URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!,
                        apiKey: groqKey,
                        model: "whisper-large-v3-turbo",
                        languageCode: lang,
                        vocabularyPrompt: prompt
                    )
                    rawText = try await cloudEngine.transcribe(wavData: capturedAudio.wavData, config: cfg)

                case .openAI:
                    let lang = localeID.split(separator: "_").first.map(String.init)
                    let prompt = vocabulary.isEmpty ? nil : vocabulary.joined(separator: ", ")
                    let cfg = OpenAICompatibleEngine.Configuration(
                        endpointURL: URL(string: "https://api.openai.com/openai/v1/audio/transcriptions")!,
                        apiKey: openAIKey,
                        model: settings.openAIModel,
                        languageCode: lang,
                        vocabularyPrompt: prompt
                    )
                    rawText = try await cloudEngine.transcribe(wavData: capturedAudio.wavData, config: cfg)

                case .customEndpoint:
                    guard let url = URL(string: settings.customEndpointURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                        throw NSError(domain: "Murmur", code: -4, userInfo: [NSLocalizedDescriptionKey: "Invalid custom server URL."])
                    }
                    let lang = localeID.split(separator: "_").first.map(String.init)
                    let prompt = vocabulary.isEmpty ? nil : vocabulary.joined(separator: ", ")
                    let cfg = OpenAICompatibleEngine.Configuration(
                        endpointURL: url,
                        apiKey: settings.customEndpointAPIKey,
                        model: settings.customEndpointModel,
                        languageCode: lang,
                        vocabularyPrompt: prompt
                    )
                    rawText = try await cloudEngine.transcribe(wavData: capturedAudio.wavData, config: cfg)
                }

                guard self.activeSessionID == sessionID else { return }

                // Stage 1: Instant on-device rule cleanup (fillers, stutters, spoken commands, snippets, casing)
                let ruleCleaned = postProcessor.process(
                    rawText,
                    removeFillerWords: removeFillers,
                    smartCapitalization: smartCaps,
                    snippets: snippets,
                    spokenCommands: spokenCommands,
                    characterBeforeCursor: focus.characterBeforeCursor
                )

                guard !ruleCleaned.isEmpty else {
                    self.transcribingIndicatorTask?.cancel()
                    dismissHUD()
                    return
                }

                // Stage 2: Optional On-Device / Local / Cloud AI Polish Pass
                var finalText = ruleCleaned
                var didPolish = false
                if polishProvider != .off {
                    let polishReq = AIPolishRequest(
                        rawText: ruleCleaned,
                        appName: focus.appName,
                        appMode: focus.appMode,
                        windowTitle: focus.windowTitle,
                        surroundingText: focus.surroundingTextBeforeCursor,
                        customVocabulary: vocabulary,
                        appAwareFormatting: appAware
                    )
                    let polished = await polishEngine.polish(
                        request: polishReq,
                        provider: polishProvider,
                        groqAPIKey: groqKey,
                        openAIAPIKey: openAIKey,
                        localLLMURL: localLLMURL,
                        localLLMModel: localLLMModel
                    )
                    finalText = polished.text
                    didPolish = polished.didPolish
                }

                guard self.activeSessionID == sessionID else { return }
                self.transcribingIndicatorTask?.cancel()

                let latencyMs = max(1, Int((CFAbsoluteTimeGetCurrent() - finalizeStart) * 1000))
                deliverTranscription(
                    finalText,
                    rawText: rawText,
                    wasPolished: didPolish,
                    focus: focus,
                    duration: duration,
                    latencyMs: latencyMs,
                    engine: effectiveEngine
                )
            } catch {
                guard self.activeSessionID == sessionID else { return }
                self.transcribingIndicatorTask?.cancel()
                showNotice(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Smart Delivery (Cursor-Aware Spacing + Insert OR Show Copy Pop-up)

    private func deliverTranscription(
        _ text: String,
        rawText: String,
        wasPolished: Bool,
        focus: FocusedInputContext,
        duration: Double,
        latencyMs: Int,
        engine: TranscriptionEngineKind
    ) {
        let wordCount = text.split { $0.isWhitespace || $0.isNewline }.count

        if focus.hasActiveInput && permissions.accessibilityGranted {
            // Apply smart leading space so consecutive dictations never glue together ("hello.How" -> "hello. How")
            let now = CFAbsoluteTimeGetCurrent()
            let sameAppRecently = (focus.bundleIdentifier != nil && focus.bundleIdentifier == lastInsertionBundleID && (now - lastInsertionTime) < 20.0)
            let insertionText = settings.smartSpacing
                ? postProcessor.applySmartLeadingSpace(
                    to: text,
                    characterBeforeCursor: focus.characterBeforeCursor,
                    assumeFollowingPreviousWord: sameAppRecently && focus.characterBeforeCursor == nil
                )
                : text

            let inserted = textInserter.insert(insertionText, restoreClipboard: settings.restoreClipboardAfterPaste)
            if inserted {
                lastInsertionBundleID = focus.bundleIdentifier
                lastInsertionTime = now
            }

            let record = DictationRecord(
                text: text,
                rawText: rawText,
                wasPolished: wasPolished,
                durationSeconds: duration,
                latencyMs: latencyMs,
                engine: engine,
                targetAppName: focus.appName,
                appMode: focus.appMode,
                insertedDirectly: inserted
            )
            history.append(record)

            if inserted {
                SoundFeedback.shared.playSuccess(enabled: settings.soundEffectsEnabled)
                hudState = .inserted(wordCount: wordCount)
                scheduleAutoDismiss(after: 0.45)
            } else {
                hudState = .noInputPopup(text: text, wordCount: wordCount, latencyMs: latencyMs, wasPolished: wasPolished)
            }
        } else {
            let record = DictationRecord(
                text: text,
                rawText: rawText,
                wasPolished: wasPolished,
                durationSeconds: duration,
                latencyMs: latencyMs,
                engine: engine,
                targetAppName: focus.appName,
                appMode: focus.appMode,
                insertedDirectly: false
            )
            history.append(record)
            SoundFeedback.shared.playSuccess(enabled: settings.soundEffectsEnabled)
            hudState = .noInputPopup(text: text, wordCount: wordCount, latencyMs: latencyMs, wasPolished: wasPolished)
        }
    }

    // MARK: - Helpers

    private func showNotice(_ message: String, isError: Bool) {
        transcribingIndicatorTask?.cancel()
        hudState = .notice(message: message, isError: isError)
        scheduleAutoDismiss(after: isError ? 3.4 : 1.3)
    }

    private func scheduleAutoDismiss(after seconds: TimeInterval) {
        autoDismissTask?.cancel()
        autoDismissTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            dismissHUD()
        }
    }

    private func startElapsedTimer() {
        stopElapsedTimer()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.hudState.isListening else { return }
                self.recordingElapsed = CFAbsoluteTimeGetCurrent() - self.recordingStartTime
            }
        }
    }

    private func stopElapsedTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    private func setupBindings() {
        settings.$triggerKey
            .dropFirst()
            .sink { [weak self] newKey in
                self?.hotkeyMonitor.triggerKey = newKey
            }
            .store(in: &cancellables)

        settings.$localeIdentifier
            .dropFirst()
            .sink { [weak self] _ in
                Task {
                    await self?.refreshNeuralAssetStatus()
                }
            }
            .store(in: &cancellables)

        permissions.$accessibilityGranted
            .removeDuplicates()
            .sink { [weak self] granted in
                if granted {
                    self?.hotkeyMonitor.refreshPermissionsIfNeeded()
                }
            }
            .store(in: &cancellables)
    }
}
