import Foundation
import Combine

public enum MurmurHUDState: Equatable {
    case idle
    case listeningHold
    case listeningHandsFree
    case transcribing
    case inserted(wordCount: Int)
    case noInputPopup(text: String, wordCount: Int, latencyMs: Int, wasPolished: Bool)
    case notice(message: String, isError: Bool)

    public var isVisible: Bool {
        if case .idle = self { return false }
        return true
    }

    public var isListening: Bool {
        switch self {
        case .listeningHold, .listeningHandsFree: return true
        default: return false
        }
    }

    public var isPopup: Bool {
        if case .noInputPopup = self { return true }
        return false
    }
}

@MainActor
public final class HistoryStore: ObservableObject {
    public static let shared = HistoryStore()

    @Published public private(set) var records: [DictationRecord] = []

    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("Murmur", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("history.json")
        }
        load()
    }

    public var stats: MurmurStats {
        MurmurStats.compute(from: records)
    }

    public func append(_ record: DictationRecord) {
        records.insert(record, at: 0)
        if records.count > 500 {
            records = Array(records.prefix(500))
        }
        save()
    }

    public func delete(_ record: DictationRecord) {
        records.removeAll { $0.id == record.id }
        save()
    }

    public func clearAll() {
        records.removeAll()
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([DictationRecord].self, from: data) else {
            return
        }
        records = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
