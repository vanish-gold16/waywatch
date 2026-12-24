//
//  Reading.swift
//  waywatch
//
//  Reading manga and comics inside the app. Everything that depends on a site lives in this folder,
//  and the switch below turns all of it off: with it on, the app is for personal use only
//
import Foundation

enum Reading {
    static let isEnabled = true

    static func isAvailable(for type: MediaType) -> Bool { isEnabled && ReadingSite(for: type) != nil }

    /// The title that is certainly this work. nil leaves the choice to the user
    static func match(for item: LibraryItem) async throws -> SiteTitle? {
        try await ReadingSite(for: item.type)?.source.match(for: item.name, year: item.year)
    }
}

/// Where the pages come from. Every type of works is read on a site of its own
enum ReadingSite: String, Codable {
    case mangaLib
    case uniComics

    init?(for type: MediaType) {
        switch type {
        case .manga: self = .mangaLib
        case .comic: self = .uniComics
        // a book is the user's own file and needs no site, see `Books`
        case .movie, .show, .anime, .game, .album, .book: return nil
        }
    }

    var title: String {
        switch self {
        case .mangaLib: "MangaLib"
        case .uniComics: "UniComics"
        }
    }

    /// The same as `MediaType.unit`, for the places that don't know the work
    var unit: String {
        switch self {
        case .mangaLib: "chapter"
        case .uniComics: "issue"
        }
    }

    var source: any ChapterSource {
        switch self {
        case .mangaLib: MangaLibClient.shared
        case .uniComics: UniComicsClient.shared
        }
    }
}

protocol ChapterSource {
    func search(_ query: String) async throws -> [SiteTitle]
    /// The same title with what the search has left out
    func details(of title: SiteTitle) async throws -> SiteTitle
    /// Only a match that nobody has to confirm
    func match(for name: String, year: Int?) async throws -> SiteTitle?
    /// From the first to the last
    func chapters(of slug: String) async throws -> [Chapter]
    func pages(of chapter: Chapter, slug: String) async throws -> [Page]
    /// A download takes many pages in a row, and a site can ask for more time between them
    func image(of page: Page, isDownload: Bool) async throws -> Data
    func cover(at url: URL) async throws -> Data
}

/// Not every site needs these
extension ChapterSource {
    func details(of title: SiteTitle) async throws -> SiteTitle { title }
    func match(for name: String, year: Int?) async throws -> SiteTitle? { nil }
    func cover(at url: URL) async throws -> Data { throw URLError(.unsupportedURL) }
}

enum ReadingError: LocalizedError, LastingError {
    case noPages
    case lostPage(Int)

    var errorDescription: String? {
        switch self {
        case .noPages: "The site has no pages here."
        case .lostPage(let number): "The site has lost page \(number)."
        }
    }
}

/// A title on one of the sites
struct ReadingLink: Hashable {
    let site: ReadingSite
    /// "34466--jeonjijeog-dogja-sijeom_" or "y-the-last-man", the site's own name for the title
    let slug: String
}

/// A title on the site, before it is linked to a work from the library
struct SiteTitle: Codable, Identifiable, Hashable {
    let slug: String
    let name: String
    /// in the language of the site
    let localName: String?
    /// "Манга", "Манхва"; the publisher of a comic
    var kind: String?
    var year: String?
    let cover: URL?

    var id: String { slug }
}

/// A chapter of a manga or an issue of a comic
struct Chapter: Codable, Identifiable, Hashable {
    let id: Int
    /// comics have none
    let volume: String?
    /// can be "10.5"; empty for an issue that has only a name
    let number: String
    let name: String?
    /// one of several translations of the same chapter
    let branch: Int?
    let team: String?
    /// early access is paid; the chapter opens for everybody on this day
    let opensAt: Date?
    /// "y-the-last-man-02", an issue on its site; chapters are asked for by their number
    var issue: String?

    var isLocked: Bool { opensAt.map { $0 > .now } ?? false }

    var title: String {
        if number.isEmpty, let name { return name }
        return "\(issue == nil ? "Chapter" : "Issue") \(number)"
    }
}

struct Page: Codable, Hashable, Identifiable {
    let number: Int
    /// without the server, when the site has several to choose from
    let path: String
    /// 0 when the site doesn't tell the size
    let width: Int
    let height: Int

    var id: Int { number }
}
