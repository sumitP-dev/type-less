import Foundation

/// One past dictation or edit.
struct HistoryEntry: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case dictation
        case edit
    }

    var id = UUID()
    var date: Date
    var kind: Kind
    var appName: String?
    /// What you said: the raw transcript, or the instruction in Edit Mode.
    var spoken: String
    /// What was typed into the app.
    var result: String
    var duration: TimeInterval
}

/// A private list of past dictations, stored only on this Mac in
/// ~/Library/Application Support/type-less/history.json (readable only by you). Never uploaded.
final class HistoryStore: ObservableObject {
    static let maxEntries = 200

    @Published private(set) var entries: [HistoryEntry] = []
    private let fileURL: URL

    init(fileURL: URL = HistoryStore.defaultFileURL) {
        self.fileURL = fileURL
        entries = HistoryStore.load(from: fileURL)
    }

    static var defaultFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("type-less", isDirectory: true).appendingPathComponent("history.json")
    }

    func add(_ entry: HistoryEntry) {
        entries = HistoryStore.adding(entry, to: entries)
        persist()
    }

    func delete(_ id: HistoryEntry.ID) {
        entries.removeAll { $0.id == id }
        persist()
    }

    func clear() {
        entries = []
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: - Pure helpers

    /// Newest first, capped at `limit`.
    static func adding(_ entry: HistoryEntry, to entries: [HistoryEntry], limit: Int = maxEntries) -> [HistoryEntry] {
        Array(([entry] + entries).prefix(limit))
    }

    /// Case- and accent-insensitive search across what was said, what was typed, and the app name.
    static func search(_ entries: [HistoryEntry], query: String) -> [HistoryEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return entries }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return entries.filter { entry in
            [entry.result, entry.spoken, entry.appName ?? ""].contains { $0.range(of: needle, options: options) != nil }
        }
    }

    // MARK: - Disk

    private static func load(from url: URL) -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
    }

    private func persist() {
        let directory = fileURL.deletingLastPathComponent()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try data.write(to: fileURL, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            // History is a convenience; failing to save it never blocks dictation.
        }
    }
}
