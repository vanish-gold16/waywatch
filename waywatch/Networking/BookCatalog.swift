//
//  BookCatalog.swift
//  waywatch
//
//  Books. No database knows both languages well: of 20 foreign and 20 Russian books Open Library has
//  found 20 and 13, and FantLab 12 and 20. So the letters of the query choose who is asked
//
import Foundation

struct BookCatalog: MediaSource {

    private let openLibrary = OpenLibraryClient()
    private let fantLab = FantLabClient()
    private let appleBooks = AppleBooksClient()

    func search(_ query: String, type: MediaType) async throws -> [Media] {
        guard query.contains(where: \.isCyrillic) else { return try await openLibrary.search(query) }
        let books = try await fantLab.search(query)
        return books.isEmpty ? try await appleBooks.search(query) : books
    }

    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media] {
        try await openLibrary.list(list, page: page)
    }

    func length(of media: Media) async throws -> MediaLength {
        switch BookOrigin(sourceId: media.sourceId) {
        case .openLibrary(let id): MediaLength(units: try await openLibrary.pages(of: id))
        case .fantLab(let id): MediaLength(units: try await fantLab.pages(of: id))
        case .appleBooks, .file: MediaLength()
        }
    }

    func details(of media: Media) async throws -> Media {
        switch BookOrigin(sourceId: media.sourceId) {
        case .openLibrary(let id):
            var media = media
            media.overview = try await openLibrary.overview(of: id) ?? ""
            return media
        case .fantLab(let id): return try await fantLab.details(of: media, id: id)
        case .appleBooks, .file: return media
        }
    }
}

/// Where a book is known from. They all share one row of numbers: Open Library counts up from zero and
/// FantLab down, and far from both are Apple Books above and what only the user's own file knows about below
nonisolated enum BookOrigin {
    case openLibrary(Int)
    case fantLab(Int)
    case appleBooks(Int)
    case file

    private static let far = 1_000_000_000_000

    init(sourceId: Int) {
        self = switch sourceId {
        case Self.far...: .appleBooks(sourceId - Self.far)
        case 0...: .openLibrary(sourceId)
        case -Self.far..<0: .fantLab(-sourceId)
        default: .file
        }
    }

    var site: String? {
        switch self {
        case .openLibrary: "Open Library"
        case .fantLab: "FantLab"
        case .appleBooks: "Apple Books"
        case .file: nil
        }
    }

    /// Page of the book on the site
    var address: String? {
        switch self {
        case .openLibrary(let id): "https://openlibrary.org/works/OL\(id)W"
        case .fantLab(let id): "https://fantlab.ru/work\(id)"
        case .appleBooks(let id): "https://books.apple.com/us/book/id\(id)"
        case .file: nil
        }
    }

    /// A new number every time for a file
    var sourceId: Int {
        switch self {
        case .openLibrary(let id): id
        case .fantLab(let id): -id
        case .appleBooks(let id): Self.far + id
        case .file: -Self.far - .random(in: 1...Self.far)
        }
    }
}
