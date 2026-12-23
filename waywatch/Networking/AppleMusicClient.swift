//
//  AppleMusicClient.swift
//  waywatch
//
//  Albums: iTunes Search for the search and Apple Music charts for the list. No key needed
//
import Foundation

struct AppleMusicClient: MediaSource {

    func search(_ query: String, type: MediaType) async throws -> [Media] {
        let url = URL(string: "https://itunes.apple.com/search")!.appending(queryItems: [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "25"),
        ])
        let answer: SearchAnswer = try await HTTP.load(URLRequest(url: url))
        return answer.results.map { album in
            Media(
                sourceId: album.collectionId,
                type: .album,
                name: album.collectionName,
                creator: album.artistName,
                poster: Self.largeArtwork(album.artworkUrl100),
                year: album.releaseDate?.leadingYear,
                genres: album.primaryGenreName.map { [$0] } ?? []
            )
        }
    }

    /// Apple has one chart, the most played albums, and gives it in a single page
    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media] {
        guard list == .popular, page == 1 else { return [] }
        let url = URL(string: "https://rss.marketingtools.apple.com/api/v2/us/music/most-played/50/albums.json")!
        let answer: ChartAnswer = try await HTTP.load(URLRequest(url: url))
        return answer.feed.results.compactMap { album in
            guard let id = Int(album.id) else { return nil }
            return Media(
                sourceId: id,
                type: .album,
                name: album.name,
                creator: album.artistName,
                poster: Self.largeArtwork(album.artworkUrl100),
                year: album.releaseDate?.leadingYear,
                // every album is also in the genre "Music"
                genres: album.genres?.map(\.name).filter { $0 != "Music" } ?? []
            )
        }
    }

    func length(of media: Media) async throws -> MediaLength {
        let url = URL(string: "https://itunes.apple.com/lookup")!.appending(queryItems: [
            URLQueryItem(name: "id", value: String(media.sourceId)),
            URLQueryItem(name: "entity", value: "song"),
        ])
        let answer: LookupAnswer = try await HTTP.load(URLRequest(url: url))
        let milliseconds = answer.results.reduce(0) { $0 + ($1.trackTimeMillis ?? 0) }
        return MediaLength(minutes: Int((Double(milliseconds) / 60_000).rounded()).nonZero)
    }

    /// The size is a part of the address, and any other can be asked for
    private static func largeArtwork(_ url: String?) -> URL? {
        url.flatMap { URL(string: $0.replacing("100x100bb", with: "600x600bb")) }
    }
}

// MARK: - Answers

private extension AppleMusicClient {

    struct SearchAnswer: Decodable {
        let results: [Album]

        struct Album: Decodable {
            let collectionId: Int
            let collectionName: String
            let artistName: String
            let artworkUrl100: String?
            let releaseDate: String?
            let primaryGenreName: String?
        }
    }

    /// The album itself comes first, then its songs; only songs have a length
    struct LookupAnswer: Decodable {
        let results: [Entry]

        struct Entry: Decodable { let trackTimeMillis: Int? }
    }

    struct ChartAnswer: Decodable {
        let feed: Feed

        struct Feed: Decodable { let results: [Album] }

        struct Album: Decodable {
            let id: String
            let name: String
            let artistName: String
            let artworkUrl100: String?
            let releaseDate: String?
            let genres: [Genre]?
        }

        struct Genre: Decodable { let name: String }
    }
}
