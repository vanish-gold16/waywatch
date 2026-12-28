//
//  AppleMusicClient.swift
//  waywatch
//
//  Albums: iTunes Search for the search and Apple Music charts for the list. No key needed
//
import Foundation

struct AppleMusicClient: MediaSource, PeopleSource {

    func search(_ query: String, type: MediaType) async throws -> [Media] {
        let url = URL(string: "https://itunes.apple.com/search")!.appending(queryItems: [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "25"),
        ])
        let answer: SearchAnswer = try await HTTP.load(URLRequest(url: url))
        return answer.results.map(media)
    }

    private func media(from album: SearchAnswer.Album) -> Media {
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
        let answer: LookupAnswer = try await HTTP.load(Self.lookup(media.sourceId, entity: "song"))
        let milliseconds = answer.results.reduce(0) { $0 + ($1.trackTimeMillis ?? 0) }
        return MediaLength(minutes: Int((Double(milliseconds) / 60_000).rounded()).nonZero)
    }

    // MARK: - Artists

    /// Two artists of one album have one number here, that of the first of them. A collection by
    /// "Various Artists" has nobody at all
    func credits(of media: Media) async throws -> [Credit] {
        let answer: ArtistAnswer = try await HTTP.load(Self.lookup(media.sourceId, entity: "musicArtist"))
        return answer.results.compactMap { entry in
            guard entry.isArtist, let id = entry.artistId, let name = entry.artistName else { return nil }
            return Credit(person: Person(sourceId: id, source: .appleMusic, name: name), role: nil)
        }
    }

    /// Without a photo and a biography: Apple keeps them to itself
    func profile(of person: Person) async throws -> PersonProfile {
        let answer: ArtistAnswer = try await HTTP.load(Self.lookup(person.sourceId, entity: "album", limit: 200))
        // the clean version of an album is an album of its own, under the same name
        let releases = answer.results.compactMap(\.album).map(media).unique(by: \.name.words)
        // a song on its own is called "Not Like Us - Single", and there can be three times as many of them as albums
        let albums = releases.filter { !$0.name.hasSuffix(" - Single") }
        let works = (albums.isEmpty ? releases : albums).map { PersonWork(media: $0, role: nil) }
        return PersonProfile(
            occupation: answer.results.first(where: \.isArtist)?.primaryGenreName,
            shelves: works.isEmpty ? [] : [.init(type: .album, works: works)]
        )
    }

    /// Something by its number, and what belongs to it
    private static func lookup(_ id: Int, entity: String, limit: Int? = nil) -> URLRequest {
        let limit = limit.map { [URLQueryItem(name: "limit", value: String($0))] } ?? []
        return URLRequest(url: URL(string: "https://itunes.apple.com/lookup")!.appending(queryItems: [
            URLQueryItem(name: "id", value: String(id)),
            URLQueryItem(name: "entity", value: entity),
        ] + limit))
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

    /// An artist and their albums, or an album and its artist
    struct ArtistAnswer: Decodable {
        let results: [Entry]

        struct Entry: Decodable {
            /// "artist" or "collection"
            let wrapperType: String?
            let artistId: Int?
            let artistName: String?
            let primaryGenreName: String?
            let collectionId: Int?
            let collectionName: String?
            let artworkUrl100: String?
            let releaseDate: String?

            var isArtist: Bool { wrapperType == "artist" }

            var album: SearchAnswer.Album? {
                guard let collectionId, let collectionName, let artistName else { return nil }
                return .init(collectionId: collectionId, collectionName: collectionName, artistName: artistName,
                             artworkUrl100: artworkUrl100, releaseDate: releaseDate, primaryGenreName: primaryGenreName)
            }
        }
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
