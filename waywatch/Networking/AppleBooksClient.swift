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
        let url = URL(string: "https://itunes.apple.com/search")!.appending(queryItems: [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "media", value: "ebook"),
            URLQueryItem(name: "limit", value: "20"),
        ])
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        return try await Self.media(from: Self.guest.send(URLRequest(url: url)))
    }

    @concurrent
    private static func media(from data: Data) async throws -> [Media] {
        try JSONDecoder().decode(Answer.self, from: data).results.map { book in
            Media(
                sourceId: BookOrigin.appleBooks(book.trackId).sourceId,
                type: .book,
                name: book.trackName,
                // the translators come after the author: "Дейл Карнеги & Т. Аболевич"
                creator: book.artistName?.split(separator: " & ").first.map(String.init),
                poster: book.artworkUrl100.flatMap { URL(string: $0.replacing("100x100bb", with: "600x600bb")) },
                overview: book.description?.withoutTags ?? "",
                year: book.releaseDate?.leadingYear,
                rating: book.rating,
                genres: book.genres?.filter { $0 != "Books" } ?? []
            )
        }
    }
}

// MARK: - Answers

private extension AppleBooksClient {

    nonisolated struct Answer: Decodable {
        let results: [Book]
    }

    nonisolated struct Book: Decodable {
        let trackId: Int
        let trackName: String
        let artistName: String?
        let artworkUrl100: String?
        let releaseDate: String?
        let genres: [String]?
        /// In HTML
        let description: String?
        /// out of 5
        let averageUserRating: Double?
        let userRatingCount: Int?

        var rating: Double? {
            guard let averageUserRating, userRatingCount ?? 0 >= 10 else { return nil }
            return averageUserRating * 2
        }
    }
}

private nonisolated extension String {
    var withoutTags: String {
        replacing(/<br\s*\/?>/, with: "\n")
            .replacing(/<[^>]+>/, with: "")
            .replacing("&#xa0;", with: " ")
            .replacing("&quot;", with: "\"")
            .replacing("&lt;", with: "<")
            .replacing("&gt;", with: ">")
            .replacing("&amp;", with: "&")
            .replacing(/\n\s*\n\s*/, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
