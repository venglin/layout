import Foundation

/// JSON-file persistence of saved layouts in ~/Library/Application Support/Layout.
final class LayoutStore {
    static let shared = LayoutStore()

    let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Layout", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("layouts.json")
    }()

    func load() -> [SavedLayout] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([SavedLayout].self, from: data)) ?? []
    }

    func save(_ layouts: [SavedLayout]) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(layouts).write(to: url, options: .atomic)
    }
}
