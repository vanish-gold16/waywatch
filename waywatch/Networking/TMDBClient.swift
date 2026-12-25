//
//  TMDBClient.swift
//  waywatch
//
//  Movies and shows. Anime is left out on purpose: it comes from AniList
//
import Foundation

struct TMDBClient: MediaSource {

    private static let baseURL = URL(string: "https://api.themoviedb.org/3/")!
    /// `poster_path` is relative to this
    private static let imageBaseURL = URL(string: "https://image.tmdb.org/t/p/w500")!

    func search(_ query: String, type: MediaType) async throws -> [Media] {
        try await load("search/\(path(for: type))", type: type, query: [URLQueryItem(name: "query", value: query)])
    }

    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media] {
        let path = switch list {
        case .popular: "trending/\(path(for: type))/week"
        case .topRated: "\(path(for: type))/top_rated"
        }
        return try await load(path, type: type, query: [URLQueryItem(name: "page", value: String(page))])
    }

    func length(of media: Media) async throws -> MediaLength {
        let work: Work = try await HTTP.load(request("\(path(for: media.type))/\(media.sourceId)"))
        guard media.type == .show else { return MediaLength(minutes: work.runtime?.nonZero) }
        let isOver = work.status == "Ended" || work.status == "Canceled"
        return MediaLength(
            // while a show is running the number only covers what is out
            units: isOver ? work.numberOfEpisodes?.nonZero : nil,
            released: isOver ? nil : work.numberOfEpisodes?.nonZero,
            minutes: await episodeMinutes(of: work, id: media.sourceId),
            seasons: seasons(of: work)
        )
    }

    /// Specials are season zero, and the whole number of episodes leaves them out as well
    private func seasons(of work: Work) -> [Int] {
        let seasons = (work.seasons ?? []).filter { $0.seasonNumber > 0 }.sorted { $0.seasonNumber < $1.seasonNumber }
        // a few shows call their seasons by years, and then a number says nothing about the place
        guard seasons.map(\.seasonNumber) == Array(seasons.indices).map({ $0 + 1 }) else { return [] }
        return seasons.map(\.episodeCount)
    }

    /// The last episode alone is a bad measure: finales run up to twice as long as the rest
    private func episodeMinutes(of work: Work, id: Int) async -> Int? {
        if let minutes = work.episodeRunTime?.first?.nonZero { return minutes }
        guard let last = work.lastEpisodeToAir else { return nil }
        let season: Season? = try? await HTTP.load(request("tv/\(id)/season/\(last.seasonNumber)"))
        // episodes still to come have no length
        let lengths = (season?.episodes ?? []).compactMap { $0.runtime?.nonZero }.sorted()
        return lengths.isEmpty ? last.runtime?.nonZero : lengths[lengths.count / 2]
    }

    /// By the numbers in the season. One that has no name yet is called "Episode 7" there
    func episodeNames(ofSeason season: Int, of show: Int) async throws -> [Int: String] {
        let answer: Season = try await HTTP.load(request("tv/\(show)/season/\(season)"))
        return answer.episodes.reduce(into: [:]) { names, episode in
            guard let number = episode.episodeNumber, let name = episode.name?.nonEmpty,
                  name.wholeMatch(of: /Episode \d+/) == nil else { return }
            names[number] = name
        }
    }

    private func path(for type: MediaType) -> String { type == .movie ? "movie" : "tv" }

    private func request(_ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appending(path: path).appending(queryItems: query))
        request.setValue("Bearer \(Secrets.tmdbToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func load(_ path: String, type: MediaType, query: [URLQueryItem]) async throws -> [Media] {
        let page: Page = try await HTTP.load(request(path, query: query))
        return page.results.filter { !$0.isAnime }.map { media(from: $0, type: type) }
    }

    private func media(from item: Item, type: MediaType) -> Media {
        Media(
            sourceId: item.id,
            type: type,
            name: item.title ?? item.name ?? "Untitled",
            poster: item.posterPath.map { Self.imageBaseURL.appending(path: $0) },
            overview: item.overview ?? "",
            year: (item.releaseDate ?? item.firstAirDate)?.leadingYear,
            rating: item.voteAverage.flatMap { $0 == 0 ? nil : $0 },
            genres: item.genreIds.compactMap { Self.genres[$0] }
        )
    }
}

// MARK: - Answer

private extension TMDBClient {

    struct Page: Decodable {
        let results: [Item]
    }

    /// Movies have `title` and `releaseDate`, shows have `name` and `firstAirDate`
    struct Item: Decodable {
        let id: Int
        let title: String?
        let name: String?
        let overview: String?
        let posterPath: String?
        let releaseDate: String?
        let firstAirDate: String?
        let voteAverage: Double?
        let genreIds: [Int]
        let originalLanguage: String?

        /// Japanese animation
        var isAnime: Bool { originalLanguage == "ja" && genreIds.contains(16) }
    }

    /// `/movie/{id}` and `/tv/{id}`; each sends its own half of these
    struct Work: Decodable {
        let runtime: Int?
        let status: String?
        let numberOfEpisodes: Int?
        /// empty for most shows, even the old ones
        let episodeRunTime: [Int]?
        let lastEpisodeToAir: Episode?
        let seasons: [Season]?

        struct Season: Decodable {
            let seasonNumber: Int
            let episodeCount: Int
        }

        struct Episode: Decodable {
            let seasonNumber: Int
            let episodeNumber: Int?
            let name: String?
            let runtime: Int?
        }
    }

    struct Season: Decodable {
        let episodes: [Work.Episode]
    }

    /// `/genre/movie/list` and `/genre/tv/list` together
    static let genres: [Int: String] = [
        28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary",
        18: "Drama", 10751: "Family", 14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music",
        9648: "Mystery", 10749: "Romance", 878: "Science Fiction", 10770: "TV Movie", 53: "Thriller",
        10752: "War", 37: "Western", 10759: "Action & Adventure", 10762: "Kids", 10763: "News",
        10764: "Reality", 10765: "Sci-Fi & Fantasy", 10766: "Soap", 10767: "Talk", 10768: "War & Politics",
    ]
}
