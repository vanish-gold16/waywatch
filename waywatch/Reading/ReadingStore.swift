//
//  ReadingStore.swift
//  waywatch
//
//  Files of the reader. One folder per title: the list of chapters and the downloaded ones
//
import Foundation

enum ReadingStore {

    /// Not in Caches: the system empties those when it runs out of space
    private static let root = URL.applicationSupportDirectory.appending(path: "Reading")

    /// "34466--jeonjijeog-dogja-sijeom_" -> "34466"; the number alone is safe as a folder name.
    /// The other site has no numbers, only short English names
    static func folder(of link: ReadingLink) -> URL {
        switch link.site {
        case .mangaLib: root.appending(path: String(link.slug.prefix { $0.isNumber }))
        case .uniComics: root.appending(path: "unicomics-\(link.slug)")
        }
    }

    // MARK: - List of chapters

    /// Kept, so that the list opens without a connection
    static func chapters(of link: ReadingLink) -> [Chapter]? {
        guard let data = try? Data(contentsOf: folder(of: link).appending(path: "chapters.json")) else { return nil }
        return try? JSONDecoder().decode([Chapter].self, from: data)
    }

    static func save(_ chapters: [Chapter], of link: ReadingLink) throws {
        try makeFolder(folder(of: link))
        try JSONEncoder().encode(chapters).write(to: folder(of: link).appending(path: "chapters.json"), options: .atomic)
    }

    /// The site takes chapters away, for example when a title gets a licence.
    /// Those already downloaded stay in the list, each in its old place
    static func merge(_ fresh: [Chapter], keeping old: [Chapter], saved: Set<Int>) -> [Chapter] {
        let ids = Set(fresh.map(\.id))
        var result = fresh
        for chapter in old where saved.contains(chapter.id) && !ids.contains(chapter.id) {
            let number = Double(chapter.number) ?? 0
            let place = result.firstIndex { (Double($0.number) ?? 0) > number } ?? result.endIndex
            result.insert(chapter, at: place)
        }
        return result
    }

    // MARK: - Pages

    /// Pages that were only read, not downloaded, go to Caches: the system may empty them
    private static func cacheFolder(of chapter: Chapter) -> URL {
        URL.cachesDirectory.appending(path: "Reading/\(chapter.id)")
    }

    static func pages(of chapter: Chapter, in link: ReadingLink) async throws -> [Page] {
        if let pages = savedPages(in: savedFolder(of: chapter.id, in: link)) ?? savedPages(in: cacheFolder(of: chapter)) { return pages }
        let file = cacheFolder(of: chapter).appending(path: "pages.json")
        let pages = try await link.site.source.pages(of: chapter, slug: link.slug)
        try FileManager.default.createDirectory(at: cacheFolder(of: chapter), withIntermediateDirectories: true)
        try JSONEncoder().encode(pages).write(to: file, options: .atomic)
        return pages
    }

    static func image(of page: Page, in chapter: Chapter, of link: ReadingLink, isDownload: Bool = false) async throws -> Data {
        let name = String(page.number)
        if let data = try? Data(contentsOf: savedFolder(of: chapter.id, in: link).appending(path: name)) { return data }
        let file = cacheFolder(of: chapter).appending(path: name)
        if let data = try? Data(contentsOf: file) { return data }
        let data = try await link.site.source.image(of: page, isDownload: isDownload)
        try? data.write(to: file, options: .atomic)
        return data
    }

    private static func savedPages(in folder: URL) -> [Page]? {
        guard let data = try? Data(contentsOf: folder.appending(path: "pages.json")) else { return nil }
        return try? JSONDecoder().decode([Page].self, from: data)
    }

    // MARK: - Downloaded chapters

    private static func savedFolder(of chapter: Int, in link: ReadingLink) -> URL {
        folder(of: link).appending(path: String(chapter))
    }

    /// A folder with a number for a name is a whole chapter, see `download`
    static func savedChapters(of link: ReadingLink) -> Set<Int> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder(of: link).path)) ?? []
        return Set(names.compactMap { Int($0) })
    }

    /// Pages gather in a folder on the side, which takes its place only when it is complete.
    /// So a chapter is either here as a whole or not here at all
    static func download(_ chapter: Chapter, of link: ReadingLink, progress: (Double) -> Void) async throws {
        let place = savedFolder(of: chapter.id, in: link)
        guard !FileManager.default.fileExists(atPath: place.path) else { return }
        let pages = try await pages(of: chapter, in: link)
        // a new name every time: a cancelled download may still be cleaning up after itself
        let draft = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: draft, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: draft) }

        for (index, page) in pages.enumerated() {
            try Task.checkCancellation()
            // pages that were already read come from Caches
            let data = try await image(of: page, in: chapter, of: link, isDownload: true)
            try data.write(to: draft.appending(path: String(page.number)))
            progress(Double(index + 1) / Double(pages.count))
        }
        try JSONEncoder().encode(pages).write(to: draft.appending(path: "pages.json"))
        try Task.checkCancellation()
        try makeFolder(folder(of: link))
        try FileManager.default.moveItem(at: draft, to: place)
        // the same pages don't need to take the space twice
        try? FileManager.default.removeItem(at: cacheFolder(of: chapter))
    }

    static func deleteSaved(_ chapter: Int, of link: ReadingLink) {
        try? FileManager.default.removeItem(at: savedFolder(of: chapter, in: link))
    }

    // MARK: - Cleaning

    static func deleteEverything(of link: ReadingLink) {
        try? FileManager.default.removeItem(at: folder(of: link))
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
