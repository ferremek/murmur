import Foundation
import Combine
import ServiceManagement

@MainActor
public final class MurmurSettings: ObservableObject {
    public static let shared = MurmurSettings()

    private let defaults = UserDefaults.standard

    @Published public var engine: TranscriptionEngineKind {
        didSet { defaults.set(engine.rawValue, forKey: Keys.engine) }
    }

    @Published public var polishProvider: AIPolishProvider {
        didSet { defaults.set(polishProvider.rawValue, forKey: Keys.polishProvider) }
    }

    @Published public var appAwareFormatting: Bool {
        didSet { defaults.set(appAwareFormatting, forKey: Keys.appAwareFormatting) }
    }

    @Published public var smartSpacing: Bool {
        didSet { defaults.set(smartSpacing, forKey: Keys.smartSpacing) }
    }

    @Published public var spokenCommandsEnabled: Bool {
        didSet { defaults.set(spokenCommandsEnabled, forKey: Keys.spokenCommandsEnabled) }
    }

    @Published public var triggerKey: TriggerKeyKind {
        didSet { defaults.set(triggerKey.rawValue, forKey: Keys.triggerKey) }
    }

    @Published public var localeIdentifier: String {
        didSet { defaults.set(localeIdentifier, forKey: Keys.localeIdentifier) }
    }

    @Published public var removeFillerWords: Bool {
        didSet { defaults.set(removeFillerWords, forKey: Keys.removeFillerWords) }
    }

    @Published public var smartCapitalization: Bool {
        didSet { defaults.set(smartCapitalization, forKey: Keys.smartCapitalization) }
    }

    @Published public var soundEffectsEnabled: Bool {
        didSet { defaults.set(soundEffectsEnabled, forKey: Keys.soundEffectsEnabled) }
    }

    @Published public var restoreClipboardAfterPaste: Bool {
        didSet { defaults.set(restoreClipboardAfterPaste, forKey: Keys.restoreClipboardAfterPaste) }
    }

    @Published public var selectedAudioInputUID: String {
        didSet { defaults.set(selectedAudioInputUID, forKey: Keys.selectedAudioInputUID) }
    }

    @Published public var avoidBluetoothHeadsetMic: Bool {
        didSet { defaults.set(avoidBluetoothHeadsetMic, forKey: Keys.avoidBluetoothHeadsetMic) }
    }

    @Published public var groqAPIKey: String {
        didSet { defaults.set(groqAPIKey, forKey: Keys.groqAPIKey) }
    }

    @Published public var openAIAPIKey: String {
        didSet { defaults.set(openAIAPIKey, forKey: Keys.openAIAPIKey) }
    }

    @Published public var openAIModel: String {
        didSet { defaults.set(openAIModel, forKey: Keys.openAIModel) }
    }

    @Published public var customEndpointURL: String {
        didSet { defaults.set(customEndpointURL, forKey: Keys.customEndpointURL) }
    }

    @Published public var customEndpointModel: String {
        didSet { defaults.set(customEndpointModel, forKey: Keys.customEndpointModel) }
    }

    @Published public var customEndpointAPIKey: String {
        didSet { defaults.set(customEndpointAPIKey, forKey: Keys.customEndpointAPIKey) }
    }

    @Published public var localLLMURL: String {
        didSet { defaults.set(localLLMURL, forKey: Keys.localLLMURL) }
    }

    @Published public var localLLMModel: String {
        didSet { defaults.set(localLLMModel, forKey: Keys.localLLMModel) }
    }

    @Published public var customVocabulary: [String] {
        didSet {
            if let data = try? JSONEncoder().encode(customVocabulary) {
                defaults.set(data, forKey: Keys.customVocabulary)
            }
        }
    }

    @Published public var snippets: [VoiceSnippet] {
        didSet {
            if let data = try? JSONEncoder().encode(snippets) {
                defaults.set(data, forKey: Keys.snippets)
            }
        }
    }

    @Published public var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    @Published public var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
            updateLaunchAtLogin(launchAtLogin)
        }
    }

    public static let commonLocales: [(id: String, name: String)] = [
        ("en_US", "English (US)"),
        ("en_GB", "English (UK)"),
        ("en_AU", "English (Australia)"),
        ("es_ES", "Spanish (Spain)"),
        ("es_MX", "Spanish (Mexico)"),
        ("fr_FR", "French"),
        ("de_DE", "German"),
        ("it_IT", "Italian"),
        ("pt_BR", "Portuguese (Brazil)"),
        ("nl_NL", "Dutch"),
        ("ja_JP", "Japanese"),
        ("ko_KR", "Korean"),
        ("zh_CN", "Chinese (Simplified)")
    ]

    private enum Keys {
        static let engine = "murmur.engine"
        static let polishProvider = "murmur.polishProvider"
        static let appAwareFormatting = "murmur.appAwareFormatting"
        static let smartSpacing = "murmur.smartSpacing"
        static let spokenCommandsEnabled = "murmur.spokenCommandsEnabled"
        static let triggerKey = "murmur.triggerKey"
        static let localeIdentifier = "murmur.localeIdentifier"
        static let removeFillerWords = "murmur.removeFillerWords"
        static let smartCapitalization = "murmur.smartCapitalization"
        static let soundEffectsEnabled = "murmur.soundEffectsEnabled"
        static let restoreClipboardAfterPaste = "murmur.restoreClipboardAfterPaste"
        static let selectedAudioInputUID = "murmur.selectedAudioInputUID"
        static let avoidBluetoothHeadsetMic = "murmur.avoidBluetoothHeadsetMic"
        static let groqAPIKey = "murmur.groqAPIKey"
        static let openAIAPIKey = "murmur.openAIAPIKey"
        static let openAIModel = "murmur.openAIModel"
        static let customEndpointURL = "murmur.customEndpointURL"
        static let customEndpointModel = "murmur.customEndpointModel"
        static let customEndpointAPIKey = "murmur.customEndpointAPIKey"
        static let localLLMURL = "murmur.localLLMURL"
        static let localLLMModel = "murmur.localLLMModel"
        static let customVocabulary = "murmur.customVocabulary"
        static let snippets = "murmur.snippets"
        static let hasCompletedOnboarding = "murmur.hasCompletedOnboarding"
        static let launchAtLogin = "murmur.launchAtLogin"
    }

    public init() {
        let savedEngine = defaults.string(forKey: Keys.engine)
            .flatMap(TranscriptionEngineKind.init(rawValue:)) ?? .appleDictation
        self.engine = savedEngine

        self.polishProvider = defaults.string(forKey: Keys.polishProvider)
            .flatMap(AIPolishProvider.init(rawValue:)) ?? .off

        self.appAwareFormatting = defaults.object(forKey: Keys.appAwareFormatting) as? Bool ?? true
        self.smartSpacing = defaults.object(forKey: Keys.smartSpacing) as? Bool ?? true
        self.spokenCommandsEnabled = defaults.object(forKey: Keys.spokenCommandsEnabled) as? Bool ?? true

        self.triggerKey = defaults.string(forKey: Keys.triggerKey)
            .flatMap(TriggerKeyKind.init(rawValue:)) ?? .fnKey

        self.localeIdentifier = defaults.string(forKey: Keys.localeIdentifier) ?? "en_US"
        self.removeFillerWords = defaults.object(forKey: Keys.removeFillerWords) as? Bool ?? true
        self.smartCapitalization = defaults.object(forKey: Keys.smartCapitalization) as? Bool ?? true
        self.soundEffectsEnabled = defaults.object(forKey: Keys.soundEffectsEnabled) as? Bool ?? false
        self.restoreClipboardAfterPaste = defaults.object(forKey: Keys.restoreClipboardAfterPaste) as? Bool ?? true
        self.selectedAudioInputUID = defaults.string(forKey: Keys.selectedAudioInputUID) ?? ""
        self.avoidBluetoothHeadsetMic = defaults.object(forKey: Keys.avoidBluetoothHeadsetMic) as? Bool ?? true
        self.groqAPIKey = defaults.string(forKey: Keys.groqAPIKey) ?? ""
        self.openAIAPIKey = defaults.string(forKey: Keys.openAIAPIKey) ?? ""
        self.openAIModel = defaults.string(forKey: Keys.openAIModel) ?? "gpt-4o-transcribe"
        self.customEndpointURL = defaults.string(forKey: Keys.customEndpointURL) ?? "http://127.0.0.1:8080/v1/audio/transcriptions"
        self.customEndpointModel = defaults.string(forKey: Keys.customEndpointModel) ?? "whisper-1"
        self.customEndpointAPIKey = defaults.string(forKey: Keys.customEndpointAPIKey) ?? ""
        self.localLLMURL = defaults.string(forKey: Keys.localLLMURL) ?? "http://127.0.0.1:11434/v1/chat/completions"
        self.localLLMModel = defaults.string(forKey: Keys.localLLMModel) ?? "qwen2.5:3b"

        if let vocabData = defaults.data(forKey: Keys.customVocabulary),
           let decoded = try? JSONDecoder().decode([String].self, from: vocabData) {
            self.customVocabulary = decoded
        } else {
            self.customVocabulary = ["Murmur", "Y Combinator", "YC", "UX", "Fn", "macOS", "GitHub", "Linear", "Cursor", "Ghostty"]
        }

        if let snippetData = defaults.data(forKey: Keys.snippets),
           let decoded = try? JSONDecoder().decode([VoiceSnippet].self, from: snippetData) {
            self.snippets = decoded
        } else {
            self.snippets = [
                VoiceSnippet(trigger: "shrug emoji", expansion: "¯\\_(ツ)_/¯")
            ]
        }

        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        self.launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)
    }

    /// One-click Groq Ultra Mode: enables Groq Whisper Large-v3 Turbo + Groq Llama 3.1 Instant AI Polish.
    public func enableGroqUltraMode() {
        engine = .groqWhisper
        polishProvider = .groq
        appAwareFormatting = true
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Non-fatal in dev builds
        }
    }
}
