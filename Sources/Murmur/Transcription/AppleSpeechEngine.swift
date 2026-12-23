import Foundation
import Speech
import AVFoundation

public enum AppleSpeechAssetState: Equatable, Sendable {
    case ready
    case notInstalled
    case downloading(Double)
    case unsupported
}

/// Ultra-low-latency macOS 26 on-device SpeechAnalyzer engine supporting both:
/// - `SpeechTranscriber` (macOS 26 Neural Speech model)
/// - `DictationTranscriber` (pre-installed on-device dictation with automatic punctuation)
/// Streams audio buffers live as the user speaks so finalization completes in ~50-120ms.
public final class AppleSpeechStreamingSession: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let inputContinuation: AsyncStream<AnalyzerInput>.Continuation
    private let resultTask: Task<String, Error>
    private let analysisTask: Task<Void, Error>
    private let audioFormat: AVAudioFormat?
    private let lock = NSLock()
    private var finished = false

    public var preferredAudioFormat: AVAudioFormat? { audioFormat }

    private init(
        analyzer: SpeechAnalyzer,
        inputContinuation: AsyncStream<AnalyzerInput>.Continuation,
        resultTask: Task<String, Error>,
        analysisTask: Task<Void, Error>,
        audioFormat: AVAudioFormat?
    ) {
        self.analyzer = analyzer
        self.inputContinuation = inputContinuation
        self.resultTask = resultTask
        self.analysisTask = analysisTask
        self.audioFormat = audioFormat
    }

    public static func start(
        preferNeuralTranscriber: Bool,
        localeIdentifier: String,
        customVocabulary: [String],
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> AppleSpeechStreamingSession {
        let requestedLocale = Locale(identifier: localeIdentifier)
        let options = SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .processLifetime)
        let context = AnalysisContext()
        if !customVocabulary.isEmpty {
            context.contextualStrings[.general] = customVocabulary
        }

        // Decide whether to use SpeechTranscriber (only if installed/ready) or DictationTranscriber
        var useNeural = false
        if preferNeuralTranscriber && SpeechTranscriber.isAvailable,
           let neuralLocale = await SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale) {
            let probe = SpeechTranscriber(locale: neuralLocale, preset: .progressiveTranscription)
            let status = await AssetInventory.status(forModules: [probe])
            if status == .installed {
                useNeural = true
            }
        }

        if useNeural,
           let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale) {
            let transcriber = SpeechTranscriber(
                locale: locale,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults, .fastResults],
                attributeOptions: []
            )
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)
            try? await analyzer.setContext(context)
            try await analyzer.prepareToAnalyze(in: format)

            let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()

            let resultTask = Task<String, Error> {
                var finalized = ""
                var volatile = ""
                for try await result in transcriber.results {
                    let chunk = String(result.text.characters)
                    if result.isFinal {
                        finalized += chunk
                        volatile = ""
                    } else {
                        volatile = chunk
                    }
                    let combined = (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
                    onPartial(combined)
                }
                return (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let analysisTask = Task<Void, Error> {
                try await analyzer.start(inputSequence: stream)
            }

            return AppleSpeechStreamingSession(
                analyzer: analyzer,
                inputContinuation: continuation,
                resultTask: resultTask,
                analysisTask: analysisTask,
                audioFormat: format
            )
        } else {
            // Fall back to DictationTranscriber (pre-installed on macOS 26 with live punctuation!)
            var resolvedLocale = await DictationTranscriber.supportedLocale(equivalentTo: requestedLocale)
            if resolvedLocale == nil {
                resolvedLocale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US"))
            }
            guard let locale = resolvedLocale else {
                throw NSError(
                    domain: "Murmur.Speech",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "No supported macOS dictation locale available."]
                )
            }

            let transcriber = DictationTranscriber(
                locale: locale,
                contentHints: [.shortForm],
                transcriptionOptions: [.punctuation],
                reportingOptions: [.volatileResults, .frequentFinalization],
                attributeOptions: []
            )
            let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
            let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)
            try? await analyzer.setContext(context)
            try await analyzer.prepareToAnalyze(in: format)

            let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()

            let resultTask = Task<String, Error> {
                var finalized = ""
                var volatile = ""
                for try await result in transcriber.results {
                    let chunk = String(result.text.characters)
                    if result.isFinal {
                        finalized += chunk
                        volatile = ""
                    } else {
                        volatile = chunk
                    }
                    let combined = (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
                    onPartial(combined)
                }
                return (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let analysisTask = Task<Void, Error> {
                try await analyzer.start(inputSequence: stream)
            }

            return AppleSpeechStreamingSession(
                analyzer: analyzer,
                inputContinuation: continuation,
                resultTask: resultTask,
                analysisTask: analysisTask,
                audioFormat: format
            )
        }
    }

    public func append(buffer: AVAudioPCMBuffer) {
        let isDone = lock.withLock { finished }
        guard !isDone else { return }
        inputContinuation.yield(AnalyzerInput(buffer: buffer))
    }

    public func finish() async throws -> String {
        let alreadyFinished: Bool = lock.withLock {
            if finished { return true }
            finished = true
            return false
        }
        if alreadyFinished { return "" }

        inputContinuation.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        _ = try? await analysisTask.value
        return try await resultTask.value
    }

    public func cancel() async {
        lock.withLock { finished = true }

        inputContinuation.finish()
        await analyzer.cancelAndFinishNow()
        analysisTask.cancel()
        resultTask.cancel()
    }
}

/// Asset manager for downloading/verifying macOS 26 Apple Neural Speech (SpeechTranscriber) models.
public enum AppleSpeechAssetManager {
    public static func checkNeuralAssetStatus(localeIdentifier: String) async -> AppleSpeechAssetState {
        guard SpeechTranscriber.isAvailable else { return .unsupported }
        let requested = Locale(identifier: localeIdentifier)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
            return .unsupported
        }
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let status = await AssetInventory.status(forModules: [module])
        switch status {
        case .installed: return .ready
        case .supported: return .notInstalled
        case .downloading: return .downloading(0.5)
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    public static func downloadNeuralAsset(
        localeIdentifier: String,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let requested = Locale(identifier: localeIdentifier)
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
            throw NSError(
                domain: "Murmur.Speech",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Locale \(localeIdentifier) is not supported for Apple Neural Speech."]
            )
        }
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        _ = try? await AssetInventory.reserve(locale: locale)

        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) else {
            onProgress(1.0)
            return
        }

        let observation = request.progress.observe(\.fractionCompleted, options: [.new]) { progress, _ in
            onProgress(progress.fractionCompleted)
        }
        defer { observation.invalidate() }

        try await request.downloadAndInstall()
        onProgress(1.0)
    }
}
