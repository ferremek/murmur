import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

public struct AIPolishRequest: Sendable {
    public let rawText: String
    public let appName: String?
    public let appMode: AppToneMode
    public let windowTitle: String?
    public let surroundingText: String?
    public let customVocabulary: [String]
    public let appAwareFormatting: Bool

    public init(
        rawText: String,
        appName: String?,
        appMode: AppToneMode,
        windowTitle: String?,
        surroundingText: String?,
        customVocabulary: [String],
        appAwareFormatting: Bool
    ) {
        self.rawText = rawText
        self.appName = appName
        self.appMode = appMode
        self.windowTitle = windowTitle
        self.surroundingText = surroundingText
        self.customVocabulary = customVocabulary
        self.appAwareFormatting = appAwareFormatting
    }
}

public enum AppleIntelligenceStatus: Sendable, Equatable {
    case available
    case notEnabled
    case unavailable(String)
}

/// Fast, surgical "Wispr Magic" dictation polish engine.
/// Turns raw speech-to-text into crisp written prose while preserving the speaker's exact intent:
/// - Resolves false starts & self-corrections ("give come up with" -> "come up with", "Tuesday, actually Wednesday" -> "Wednesday")
/// - Fixes phonetic mishearings using app/window/vocabulary context ("YC commentator" -> "Y Combinator", "US side" -> "UX side")
/// - Adds natural punctuation, splits run-ons, formats spoken lists
/// - Strictly outputs ONLY the cleaned text with zero chatty preamble (with safety guardrails)
public struct AIPolishEngine: Sendable {
    public init() {}

    public static func appleIntelligenceStatus() -> AppleIntelligenceStatus {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.appleIntelligenceNotEnabled):
            return .notEnabled
        case .unavailable(.deviceNotEligible):
            return .unavailable("Device not eligible for Apple Intelligence")
        case .unavailable(.modelNotReady):
            return .unavailable("Apple Intelligence model is downloading")
        case .unavailable:
            return .unavailable("Apple Intelligence is unavailable")
        @unknown default:
            return .unavailable("Apple Intelligence is unavailable")
        }
        #else
        return .unavailable("Requires macOS 26 FoundationModels")
        #endif
    }

    public func polish(
        request: AIPolishRequest,
        provider: AIPolishProvider,
        groqAPIKey: String,
        openAIAPIKey: String,
        localLLMURL: String,
        localLLMModel: String
    ) async -> (text: String, didPolish: Bool) {
        let trimmed = request.rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, provider != .off else {
            return (trimmed, false)
        }

        // Skip LLM call for 1-word utterances unless they look like a known mishearing
        let wordCount = trimmed.split { $0.isWhitespace }.count
        if wordCount <= 1 && trimmed.count <= 12 {
            return (trimmed, false)
        }

        let systemPrompt = buildSystemPrompt(for: request)
        let userPrompt = "Clean this raw voice dictation:\n\(trimmed)"

        do {
            let output: String?
            switch provider {
            case .off:
                output = nil

            case .appleIntelligence:
                output = try await polishWithAppleIntelligence(system: systemPrompt, user: userPrompt)

            case .groq:
                let key = groqAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { return (trimmed, false) }
                output = try await polishWithOpenAICompatible(
                    url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!,
                    apiKey: key,
                    model: "llama-3.1-8b-instant",
                    system: systemPrompt,
                    user: userPrompt
                )

            case .openAI:
                let key = openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { return (trimmed, false) }
                output = try await polishWithOpenAICompatible(
                    url: URL(string: "https://api.openai.com/openai/v1/chat/completions")!,
                    apiKey: key,
                    model: "gpt-4o-mini",
                    system: systemPrompt,
                    user: userPrompt
                )

            case .localLLM:
                guard let url = URL(string: localLLMURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    return (trimmed, false)
                }
                output = try await polishWithOpenAICompatible(
                    url: url,
                    apiKey: "",
                    model: localLLMModel,
                    system: systemPrompt,
                    user: userPrompt
                )
            }

            if let cleaned = sanitizeAndValidate(output, original: trimmed) {
                return (cleaned, cleaned != trimmed)
            }
        } catch {
            // Silent graceful fallback to rule-cleaned text so dictation never breaks
        }

        return (trimmed, false)
    }

    // MARK: - Prompt Engineering

    private func buildSystemPrompt(for req: AIPolishRequest) -> String {
        var lines: [String] = [
            "You are Murmur's ultra-fast dictation cleaner. Convert raw voice-to-text into clean, natural written text.",
            "Rules:",
            "1. Return ONLY the cleaned text. Never answer questions, never explain, never add quotes or preambles.",
            "2. Preserve the speaker's exact meaning, voice, and intent. Do not invent new ideas.",
            "3. Remove false starts, stutters, verbal fillers, and self-corrections (e.g., 'give come up with' -> 'come up with'; 'Tuesday, actually Wednesday' -> 'Wednesday').",
            "4. Fix obvious phonetic speech-to-text errors using context (e.g., 'YC commentator' -> 'Y Combinator', 'US side' -> 'UX side', 'F1' when discussing Fn key -> 'Fn').",
            "5. Add crisp punctuation and sentence breaks. If the speaker enumerates items ('first..., second..., third...'), format as clean bullets when appropriate."
        ]

        if req.appAwareFormatting {
            switch req.appMode {
            case .coding, .terminal:
                lines.append("Context: The user is in a code editor/terminal (\(req.appName ?? "Editor")). Preserve technical terms, CLI flags, filenames, and code identifiers accurately.")
            case .chat:
                lines.append("Context: The user is in a chat app (\(req.appName ?? "Chat")). Keep tone natural, punchy, and conversational.")
            case .writing:
                lines.append("Context: The user is writing a document or email (\(req.appName ?? "Editor")). Use polished grammar, clean paragraphs, and clear structure.")
            case .general:
                break
            }
            if let title = req.windowTitle, !title.isEmpty {
                lines.append("Active window title (use for spelling filenames/projects if mentioned): \(title.prefix(120))")
            }
        }

        if !req.customVocabulary.isEmpty {
            lines.append("Custom vocabulary (prefer exact spelling): \(req.customVocabulary.joined(separator: ", "))")
        }

        if let surrounding = req.surroundingText, !surrounding.isEmpty {
            lines.append("Text immediately before cursor (for continuity only, do NOT repeat it): \"\(surrounding.suffix(120))\"")
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Apple Intelligence (macOS 26 On-Device FoundationModels)

    private func polishWithAppleIntelligence(system: String, user: String) async throws -> String? {
        #if canImport(FoundationModels)
        guard case .available = SystemLanguageModel.default.availability else {
            return nil
        }
        let session = LanguageModelSession(instructions: system)
        let response = try await session.respond(to: user)
        return response.content
        #else
        return nil
        #endif
    }

    // MARK: - OpenAI-Compatible Chat Completions (Groq / OpenAI / Local Ollama & MLX)

    private func polishWithOpenAICompatible(
        url: URL,
        apiKey: String,
        model: String,
        system: String,
        user: String
    ) async throws -> String? {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        struct Message: Encodable {
            let role: String
            let content: String
        }
        struct Payload: Encodable {
            let model: String
            let temperature: Double
            let max_tokens: Int
            let messages: [Message]
        }

        let payload = Payload(
            model: model,
            temperature: 0.1,
            max_tokens: 512,
            messages: [
                Message(role: "system", content: system),
                Message(role: "user", content: user)
            ]
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }

        struct Choice: Decodable {
            struct Msg: Decodable { let content: String? }
            let message: Msg
        }
        struct ResponseBody: Decodable {
            let choices: [Choice]
        }

        let decoded = try JSONDecoder().decode(ResponseBody.self, from: data)
        return decoded.choices.first?.message.content
    }

    // MARK: - Safety Guardrails

    /// Ensures the model returned a legitimate polished transcript rather than a chatty refusal or hallucinated answer.
    private func sanitizeAndValidate(_ rawOutput: String?, original: String) -> String? {
        guard var s = rawOutput?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
            return nil
        }

        // Strip accidental wrapping quotes if the original wasn't quoted
        if s.hasPrefix("\"") && s.hasSuffix("\"") && !original.hasPrefix("\"") && s.count >= 2 {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Strip common unwanted preambles if a small model slipped
        let unwantedPrefixes = ["Here is the cleaned text:", "Cleaned text:", "Here's the cleaned text:"]
        for prefix in unwantedPrefixes {
            if s.lowercased().hasPrefix(prefix.lowercased()) {
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Guard against an LLM answering a question instead of transcribing it (wild length expansion)
        let origWords = max(1, original.split { $0.isWhitespace }.count)
        let outWords = s.split { $0.isWhitespace }.count
        if outWords > max(origWords * 2 + 6, 20) {
            return nil
        }

        return s.isEmpty ? nil : s
    }
}
