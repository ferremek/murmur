import Foundation

public enum TranscriptionEngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case parakeetLocal = "parakeet_local"
    case appleNeural = "apple_neural"
    case appleDictation = "apple_dictation"
    case groqWhisper = "groq_whisper"
    case openAI = "openai"
    case customEndpoint = "custom_endpoint"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .parakeetLocal: return "Parakeet TDT v3 (Neural Engine)"
        case .appleNeural: return "Apple Neural Speech"
        case .appleDictation: return "Apple On-Device Dictation"
        case .groqWhisper: return "Groq Whisper Large-v3 Turbo"
        case .openAI: return "OpenAI GPT-4o Transcribe"
        case .customEndpoint: return "Custom Whisper Server"
        }
    }

    public var badge: String {
        switch self {
        case .parakeetLocal: return "On-Device · Best Accuracy"
        case .appleNeural: return "On-Device · Apple Neural"
        case .appleDictation: return "On-Device · Instant"
        case .groqWhisper: return "Cloud · Ultra-Accurate"
        case .openAI: return "Cloud · Premium"
        case .customEndpoint: return "Local / Self-Hosted"
        }
    }

    public var subtitle: String {
        switch self {
        case .parakeetLocal:
            return "NVIDIA Parakeet TDT v3 CoreML running 100% locally on your Apple Neural Engine (~150ms, 25 languages, built-in punctuation)."
        case .appleNeural:
            return "macOS 26 Apple Neural Engine streaming model. Private & offline."
        case .appleDictation:
            return "Pre-installed macOS 26 on-device dictation engine with live streaming (~120ms)."
        case .groqWhisper:
            return "Open-source Whisper Large-v3 Turbo on Groq LPUs (~200ms). Optional cloud."
        case .openAI:
            return "OpenAI's gpt-4o-transcribe model. Optional cloud."
        case .customEndpoint:
            return "Connect any OpenAI-compatible local server (whisper.cpp, mlx-whisper, Faster-Whisper)."
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .groqWhisper, .openAI: return true
        case .parakeetLocal, .appleNeural, .appleDictation, .customEndpoint: return false
        }
    }

    public var isOnDevice: Bool {
        switch self {
        case .parakeetLocal, .appleNeural, .appleDictation, .customEndpoint: return true
        case .groqWhisper, .openAI: return false
        }
    }
}

public enum AIPolishProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case off = "off"
    case appleIntelligence = "apple_intelligence"
    case groq = "groq"
    case openAI = "openai"
    case localLLM = "local_llm"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off (Rule-Based Only)"
        case .appleIntelligence: return "Apple Intelligence (On-Device)"
        case .groq: return "Groq Llama 3.1 Instant"
        case .openAI: return "OpenAI GPT-4o Mini"
        case .localLLM: return "Local LLM (Ollama / MLX)"
        }
    }

    public var badge: String {
        switch self {
        case .off: return "0ms"
        case .appleIntelligence: return "On-Device · Free"
        case .groq: return "~140ms · Fastest"
        case .openAI: return "~280ms · Accurate"
        case .localLLM: return "Local · Private"
        }
    }

    public var subtitle: String {
        switch self {
        case .off:
            return "Runs instant local filler removal, stutter cleanup, smart spacing & snippets."
        case .appleIntelligence:
            return "Uses macOS 26 on-device FoundationModels to fix false starts, grammar & context."
        case .groq:
            return "Uses your Groq key with llama-3.1-8b-instant for Wispr-grade cleanup in ~140ms."
        case .openAI:
            return "Uses your OpenAI key with gpt-4o-mini for crisp, context-aware prose."
        case .localLLM:
            return "Connect Ollama, LM Studio, or mlx-lm (OpenAI-compatible /v1/chat/completions)."
        }
    }
}

public enum AppToneMode: String, Codable, Sendable {
    case coding
    case terminal
    case chat
    case writing
    case general

    public var label: String {
        switch self {
        case .coding: return "Code"
        case .terminal: return "Terminal"
        case .chat: return "Chat"
        case .writing: return "Writing"
        case .general: return "General"
        }
    }
}

public enum TriggerKeyKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case fnKey = "fn"
    case rightOption = "right_option"
    case rightCommand = "right_command"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fnKey: return "Fn (Globe)"
        case .rightOption: return "Right Option (⌥)"
        case .rightCommand: return "Right Command (⌘)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .fnKey: return "fn"
        case .rightOption: return "⌥"
        case .rightCommand: return "⌘"
        }
    }

    public var keyCode: UInt16 {
        switch self {
        case .fnKey: return 63        // kVK_Function
        case .rightOption: return 61  // kVK_RightOption
        case .rightCommand: return 54 // kVK_RightCommand
        }
    }

    /// Matches the primary keyCode (and macOS Globe keyCode 179 for Fn/Globe keyboards).
    public func matches(keyCode: UInt16) -> Bool {
        switch self {
        case .fnKey:
            return keyCode == 63 || keyCode == 179
        case .rightOption:
            return keyCode == 61
        case .rightCommand:
            return keyCode == 54
        }
    }
}

public struct VoiceSnippet: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var trigger: String
    public var expansion: String

    public init(id: UUID = UUID(), trigger: String, expansion: String) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
    }
}

public struct DictationRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let text: String
    public let rawText: String?
    public let wasPolished: Bool
    public let timestamp: Date
    public let durationSeconds: Double
    public let latencyMs: Int
    public let engine: TranscriptionEngineKind
    public let targetAppName: String?
    public let appMode: AppToneMode?
    public let insertedDirectly: Bool

    public var wordCount: Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }

    public init(
        id: UUID = UUID(),
        text: String,
        rawText: String? = nil,
        wasPolished: Bool = false,
        timestamp: Date = Date(),
        durationSeconds: Double,
        latencyMs: Int,
        engine: TranscriptionEngineKind,
        targetAppName: String?,
        appMode: AppToneMode? = nil,
        insertedDirectly: Bool
    ) {
        self.id = id
        self.text = text
        self.rawText = rawText
        self.wasPolished = wasPolished
        self.timestamp = timestamp
        self.durationSeconds = durationSeconds
        self.latencyMs = latencyMs
        self.engine = engine
        self.targetAppName = targetAppName
        self.appMode = appMode
        self.insertedDirectly = insertedDirectly
    }

    // Backwards-compatible decoding for existing history.json files
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        rawText = try c.decodeIfPresent(String.self, forKey: .rawText)
        wasPolished = try c.decodeIfPresent(Bool.self, forKey: .wasPolished) ?? false
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        durationSeconds = try c.decode(Double.self, forKey: .durationSeconds)
        latencyMs = try c.decode(Int.self, forKey: .latencyMs)
        engine = try c.decode(TranscriptionEngineKind.self, forKey: .engine)
        targetAppName = try c.decodeIfPresent(String.self, forKey: .targetAppName)
        appMode = try c.decodeIfPresent(AppToneMode.self, forKey: .appMode)
        insertedDirectly = try c.decode(Bool.self, forKey: .insertedDirectly)
    }
}

public struct MurmurStats: Sendable {
    public let totalWords: Int
    public let totalDictations: Int
    public let averageLatencyMs: Int
    public let estimatedMinutesSaved: Double
    public let wordsToday: Int

    public static func compute(from records: [DictationRecord], now: Date = Date()) -> MurmurStats {
        let totalWords = records.reduce(0) { $0 + $1.wordCount }
        let totalDictations = records.count
        let avgLatency = records.isEmpty ? 0 : records.reduce(0) { $0 + $1.latencyMs } / records.count

        // Average typing speed ~45 WPM vs speaking ~150 WPM.
        let typingMinutes = Double(totalWords) / 45.0
        let speakingMinutes = Double(totalWords) / 150.0
        let savedMinutes = max(0, typingMinutes - speakingMinutes)

        let calendar = Calendar.current
        let wordsToday = records
            .filter { calendar.isDate($0.timestamp, inSameDayAs: now) }
            .reduce(0) { $0 + $1.wordCount }

        return MurmurStats(
            totalWords: totalWords,
            totalDictations: totalDictations,
            averageLatencyMs: avgLatency,
            estimatedMinutesSaved: savedMinutes,
            wordsToday: wordsToday
        )
    }
}
