//
//  ReadingStore.swift
//  waywatch
//
//  Files of the reader. One folder per title: the list of chapters, and later the pages
//
import Foundation

enum ReadingStore {

    /// Not in Caches: the system empties those when it runs out of space
    private static let root = URL.applicationSupportDirectory.appending(path: "Reading")

    /// "34466--jeonjijeog-dogja-sijeom_" -> "34466"; the number alone is safe as a folder name
    private static func folder(of slug: String) -> URL {
        root.appending(path: String(slug.prefix { $0.isNumber }))
    }

    // MARK: - List of chapters

    /// Kept, so that the list opens without a connection
    static func chapters(of slug: String) -> [Chapter]? {
        guard let data = try? Data(contentsOf: folder(of: slug).appending(path: "chapters.json")) else { return nil }
        return try? JSONDecoder().decode([Chapter].self, from: data)
    }

    static func save(_ chapters: [Chapter], of slug: String) throws {
        try makeFolder(folder(of: slug))
        try JSONEncoder().encode(chapters).write(to: folder(of: slug).appending(path: "chapters.json"), options: .atomic)
    }

    static func deleteEverything(of slug: String) {
        try? FileManager.default.removeItem(at: folder(of: slug))
    }

    private static func makeFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // everything here can be downloaded again, so it has no place in a backup
        var root = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
    }
}
