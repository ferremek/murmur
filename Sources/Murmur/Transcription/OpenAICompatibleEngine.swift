import Foundation

/// Zero-dependency multipart WAV transcription client for:
/// - Groq Whisper Large-v3 Turbo (`whisper-large-v3-turbo`)
/// - OpenAI (`gpt-4o-transcribe` / `whisper-1`)
/// - Any custom OpenAI-compatible local server (`whisper.cpp`, `mlx-whisper`, `faster-whisper-server`)
public struct OpenAICompatibleEngine: Sendable {
    public struct Configuration: Sendable {
        public let endpointURL: URL
        public let apiKey: String
        public let model: String
        public let languageCode: String?
        public let vocabularyPrompt: String?

        public init(
            endpointURL: URL,
            apiKey: String,
            model: String,
            languageCode: String?,
            vocabularyPrompt: String?
        ) {
            self.endpointURL = endpointURL
            self.apiKey = apiKey
            self.model = model
            self.languageCode = languageCode
            self.vocabularyPrompt = vocabularyPrompt
        }
    }

    public init() {}

    public func transcribe(wavData: Data, config: Configuration) async throws -> String {
        guard wavData.count > 44 else { return "" }

        let boundary = "MurmurBoundary-\(UUID().uuidString)"
        var request = URLRequest(url: config.endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }

        var body = Data()

        func appendField(name: String, value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField(name: "model", value: config.model)
        appendField(name: "response_format", value: "json")
        appendField(name: "temperature", value: "0")

        if let lang = config.languageCode, !lang.isEmpty {
            appendField(name: "language", value: lang)
        }

        if let prompt = config.vocabularyPrompt, !prompt.isEmpty {
            appendField(name: "prompt", value: prompt)
        }

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"murmur.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wavData)
        body.append("\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(
                domain: "Murmur.Cloud",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid response from transcription server."]
            )
        }

        guard (200...299).contains(http.statusCode) else {
            let serverMessage = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(
                domain: "Murmur.Cloud",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Transcription API error (\(http.statusCode)): \(serverMessage.prefix(180))"]
            )
        }

        struct JSONResponse: Decodable {
            let text: String
        }
        let decoded = try JSONDecoder().decode(JSONResponse.self, from: data)
        return decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
