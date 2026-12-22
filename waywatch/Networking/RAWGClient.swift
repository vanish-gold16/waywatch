//
//  RAWGClient.swift
//  waywatch
//
//  Games. The key is free: https://rawg.io/apidocs
//
import Foundation

struct RAWGClient: MediaSource {

    private static let baseURL = URL(string: "https://api.rawg.io/api/")!

    func search(_ query: String, type: MediaType) async throws -> [Media] {
        try await load([
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "exclude_additions", value: "true"),
        ])
    }

    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media] {
        let order = switch list {
        case .popular: [
            URLQueryItem(name: "dates", value: Self.lastYear),
            URLQueryItem(name: "ordering", value: "-added"),
        ]
        case .topRated: [URLQueryItem(name: "ordering", value: "-metacritic")]
        }
        return try await load(order + [URLQueryItem(name: "page", value: String(page))])
    }

    /// Lists come without descriptions, only a single game has one
    func overview(of media: Media) async throws -> String {
        let game: Description = try await HTTP.load(request("games/\(media.sourceId)"))
        // some descriptions repeat themselves in Spanish after the English text
        let english = game.description?.components(separatedBy: "<p>Español").first
        return english?.strippingHTML ?? ""
    }

    private func load(_ query: [URLQueryItem]) async throws -> [Media] {
        let page: Page = try await HTTP.load(request("games", query: query + [URLQueryItem(name: "page_size", value: "20")]))
        return Self.withoutFanProjects(page.results).map { game in
            Media(
                sourceId: game.id,
                type: .game,
                name: game.name,
                poster: game.backgroundImage,
                year: game.released?.leadingYear,
                // out of 5
                rating: game.rating.flatMap { $0 == 0 ? nil : $0 * 2 },
                genres: game.genres?.map(\.name) ?? []
            )
        }
    }

    /// RAWG is full of demakes, jam games and mods that nobody has in their library.
    /// If that is all there is, they stay: it may be the rare game the user looks for
    private static func withoutFanProjects(_ games: [Game]) -> [Game] {
        let known = games.filter { ($0.added ?? 0) >= 10 }
        return known.isEmpty ? games : known
    }

    private func request(_ path: String, query: [URLQueryItem] = []) throws -> URLRequest {
        guard !Secrets.rawgKey.isEmpty else { throw SourceError.missingKey("RAWG") }
        let key = URLQueryItem(name: "key", value: Secrets.rawgKey)
        return URLRequest(url: Self.baseURL.appending(path: path).appending(queryItems: [key] + query))
    }

    /// "2025-12-22,2026-12-22"
    private static var lastYear: String {
        let yearAgo = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now
        return [yearAgo, .now].map { $0.formatted(.iso8601.year().month().day()) }.joined(separator: ",")
    }
}

// MARK: - Answer

private extension RAWGClient {

    struct Page: Decodable { let results: [Game] }

    struct Game: Decodable {
        let id: Int
        let name: String
        let released: String?
        let backgroundImage: URL?
        let rating: Double?
        /// how many RAWG users have the game in their library
        let added: Int?
        let genres: [Genre]?

        struct Genre: Decodable { let name: String }
    }

    struct Description: Decodable { let description: String? }
}
