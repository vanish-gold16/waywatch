//
//  AppleBooksClient.swift
//  waywatch
//
//  Russian books that FantLab doesn't keep, mostly self-help and work: "Чистый код". The shop knows
//  an edition and not the book itself, so the year can be that of the edition, and nobody counts the pages
//
import Foundation

struct AppleBooksClient {

    private static let guest = Guest()
    private static var turn = Turn(every: .seconds(1))

    func search(_ query: String) async throws -> [Media] {
        try await Self.media(from: load("search", query: ["term": query, "media": "ebook", "limit": "20"]))
    }

    /// The translators have numbers of their own, and the first one is the author's
    func authors(of id: Int) async throws -> [Person] {
        let book = try await Self.books(from: load("lookup", query: ["id": String(id)])).first
        guard let book, let artistId = book.artistId, let name = book.author else { return [] }
        return [Person(sourceId: artistId, source: .appleBooks, name: name)]
    }

    /// The shop has only the books
    func profile(of id: Int) async throws -> PersonProfile {
        let books = try await Self.media(from: load("lookup", query: ["id": String(id), "entity": "ebook", "limit": "100"]))
        return PersonProfile(shelves: .books(books))
    }

    private func load(_ path: String, query: [String: String]) async throws -> Data {
        let url = URL(string: "https://itunes.apple.com/")!.appending(path: path)
            .appending(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        return try await Self.guest.send(URLRequest(url: url))
    }

    @concurrent
    private static func books(from data: Data) async throws -> [Book] {
        try JSONDecoder().decode(Answer.self, from: data).results.compactMap(\.book)
    }

    @concurrent
    private static func media(from data: Data) async throws -> [Media] {
        let found = try await books(from: data).map { book in
            Media(
                sourceId: BookOrigin.appleBooks(book.trackId).sourceId,
                type: .book,
                name: book.trackName,
                creator: book.author,
                poster: book.artworkUrl100.flatMap { URL(string: $0.replacing("100x100bb", with: "600x600bb")) },
                overview: book.description?.withoutTags ?? "",
                year: book.releaseDate?.leadingYear,
                rating: book.rating,
                genres: book.genres?.filter { $0 != "Books" } ?? []
            )
        }
        // a classic is on sale ten times over, and the earliest of the years is nearest to the real one
        return found.reduce(into: []) { books, book in
            if let twin = books.firstIndex(where: { $0.name.words == book.name.words && $0.creator == book.creator }) {
                books[twin].year = [books[twin].year, book.year].compactMap(\.self).min()
            } else {
                books.append(book)
            }
        }
    }
}

// MARK: - Answers

private extension AppleBooksClient {

    nonisolated struct Answer: Decodable {
        let results: [Entry]

        /// Before the books of an author goes the author
        struct Entry: Decodable {
            let book: Book?

            init(from decoder: any Decoder) throws { book = try? Book(from: decoder) }
        }
    }

    nonisolated struct Book: Decodable {
        let trackId: Int
        let trackName: String
        let artistName: String?
        let artistId: Int?
        let artworkUrl100: String?
        let releaseDate: String?
        let genres: [String]?
        /// In HTML
        let description: String?
        /// out of 5
        let averageUserRating: Double?
        let userRatingCount: Int?

        /// The translators come after the author: "Дейл Карнеги & Т. Аболевич"
        var author: String? { artistName?.split(separator: " & ").first.map(String.init) }

        var rating: Double? {
            guard let averageUserRating, userRatingCount ?? 0 >= 10 else { return nil }
            return averageUserRating * 2
        }
    }
}
