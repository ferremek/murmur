import Foundation
import FluidAudio

public enum ParakeetModelState: Equatable, Sendable {
    case notInstalled
    case downloading(progress: Double, detail: String)
    case loading
    case ready
    case failed(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// 100% On-Device NVIDIA Parakeet TDT v3 engine powered by FluidAudio & Apple Neural Engine (CoreML).
/// - 25 European languages (including English & Dutch) with built-in punctuation & capitalization
/// - Native decode-time custom vocabulary hotword biasing (`setCustomVocabulary`)
/// - Stays warm in memory for ~100–200ms local inference with zero cloud calls
public actor ParakeetLocalEngine {
    public static let shared = ParakeetLocalEngine()

    private var asrManager: AsrManager?
    private var isLoading = false

    public nonisolated func isCachedOnDisk() -> Bool {
        let cacheDir = AsrModels.defaultCacheDirectory(for: .v3)
        return AsrModels.modelsExist(at: cacheDir, version: .v3)
    }

    public func isLoaded() -> Bool {
        asrManager != nil
    }

    public func prepare(
        onProgress: @escaping @Sendable (Double, String) -> Void
    ) async throws {
        if asrManager != nil { return }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let models = try await AsrModels.downloadAndLoad(
            version: .v3,
            progressHandler: { progress in
                let label: String
                switch progress.phase {
                case .listing:
                    label = "Checking Parakeet TDT v3 files…"
                case .downloading(let done, let total):
                    label = "Downloading Parakeet TDT v3 (\(done)/\(total))…"
                case .compiling(let name):
                    label = "Optimizing \(name) for Apple Neural Engine…"
                }
                onProgress(progress.fractionCompleted, label)
            }
        )

        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        self.asrManager = manager
    }

    public func transcribe(
        samples16k: [Float],
        customVocabulary: [String]
    ) async throws -> String {
        guard let manager = asrManager else {
            throw NSError(
                domain: "Murmur.Parakeet",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Parakeet TDT v3 model is not loaded yet."]
            )
        }

        // Pad short utterances slightly to satisfy Parakeet's minimum sample threshold (~0.5s)
        var padded = samples16k
        if padded.count < 16_000 {
            padded.append(contentsOf: repeatElement(0.0 as Float, count: 16_000 - padded.count))
        }

        let terms = customVocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 3 }
            .map { CustomVocabularyTerm(text: $0) }
        await manager.setCustomVocabulary(terms)

        var decoderState = TdtDecoderState.make(decoderLayers: 2)
        let result = try await manager.transcribe(padded, decoderState: &decoderState)
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
