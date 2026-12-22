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

    private func path(for type: MediaType) -> String { type == .movie ? "movie" : "tv" }

    private func load(_ path: String, type: MediaType, query: [URLQueryItem]) async throws -> [Media] {
        var request = URLRequest(url: Self.baseURL.appending(path: path).appending(queryItems: query))
        request.setValue("Bearer \(Secrets.tmdbToken)", forHTTPHeaderField: "Authorization")
        let page: Page = try await HTTP.load(request)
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

    /// `/genre/movie/list` and `/genre/tv/list` together
    static let genres: [Int: String] = [
        28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary",
        18: "Drama", 10751: "Family", 14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music",
        9648: "Mystery", 10749: "Romance", 878: "Science Fiction", 10770: "TV Movie", 53: "Thriller",
        10752: "War", 37: "Western", 10759: "Action & Adventure", 10762: "Kids", 10763: "News",
        10764: "Reality", 10765: "Sci-Fi & Fantasy", 10766: "Soap", 10767: "Talk", 10768: "War & Politics",
    ]
}
