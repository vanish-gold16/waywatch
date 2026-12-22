//
//  IGDBClient.swift
//  waywatch
//
//  Games. IGDB belongs to Twitch, so the keys come from https://dev.twitch.tv/console/apps
//  The limit is 4 requests a second
//
import Foundation

struct IGDBClient: MediaSource {

    private static let gamesURL = URL(string: "https://api.igdb.com/v4/games")!
    private static let tokenURL = URL(string: "https://id.twitch.tv/oauth2/token")!
    private static let pageSize = 20

    /// Games on their own: main game, expansion, standalone expansion, episode, remake,
    /// remaster, expanded game. Not DLC, bundles, mods, ports and updates, unless they
    /// are as well known as a game. Special editions have a `version_parent`
    private static let isGame = "version_parent = null & (game_type = (0,2,4,6,8,9,10) | total_rating_count > 50)"

    func search(_ query: String, type: MediaType) async throws -> [Media] {
        // the words go inside quotes, so quotes of their own would end them too early
        let words = query.replacing(/["\\]/, with: " ")
        // IGDB hardly sorts what it finds: Breath of the Wild is not even in the first 50 for "zelda".
        // So take a lot and put the best known games first
        let games = try await load("search \"\(words)\"; where \(Self.isGame); limit 200;")
        return games.sorted { $0.fame > $1.fame }.prefix(50).map(media)
    }

    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media] {
        let order: String
        switch list {
        case .popular:
            // the most rated games of the last year
            let now = Int(Date.now.timeIntervalSince1970)
            let yearAgo = now - 365 * 24 * 60 * 60
            order = "where \(Self.isGame) & first_release_date > \(yearAgo) & first_release_date < \(now); sort total_rating_count desc;"
        case .topRated:
            // with fewer ratings the top fills up with games that three people gave 100
            order = "where \(Self.isGame) & total_rating_count > 200; sort total_rating desc;"
        }
        return try await load("\(order) limit \(Self.pageSize); offset \((page - 1) * Self.pageSize);").map(media)
    }

    private func load(_ query: String) async throws -> [Game] {
        var request = URLRequest(url: Self.gamesURL)
        request.httpMethod = "POST"
        request.setValue(Secrets.igdbClientID, forHTTPHeaderField: "Client-ID")
        request.setValue("Bearer \(try await Self.accessToken())", forHTTPHeaderField: "Authorization")
        let fields = "name,summary,cover.image_id,first_release_date,total_rating,total_rating_count,hypes,genres.name,url"
        request.httpBody = Data("fields \(fields); \(query)".utf8)
        return try await HTTP.load(request)
    }

    private func media(from game: Game) -> Media {
        Media(
            sourceId: game.id,
            type: .game,
            name: game.name,
            poster: game.cover?.imageId.flatMap {
                URL(string: "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/\($0).jpg")
            },
            overview: game.summary ?? "",
            year: game.firstReleaseDate.map { Self.year(of: $0) },
            // out of 100
            rating: game.totalRating.map { $0 / 10 },
            genres: game.genres?.map(\.name) ?? [],
            page: game.url
        )
    }

    /// Release dates are midnights in Greenwich; in local time January 1 could turn into December 31
    private static func year(of timestamp: Int) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.component(.year, from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    // MARK: - Token

    /// Lives for about two months, so one for each launch is enough.
    /// It is a task and not a string so that requests sent together wait for the same token
    private static var token: Task<String, Error>?

    private static func accessToken() async throws -> String {
        let task = token ?? Task { try await requestToken() }
        token = task
        do {
            return try await task.value
        } catch {
            // a failure must not stay until the next launch
            token = nil
            throw error
        }
    }

    private static func requestToken() async throws -> String {
        guard !Secrets.igdbClientID.isEmpty, !Secrets.igdbClientSecret.isEmpty else {
            throw SourceError.missingKey("IGDB")
        }
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "client_id", value: Secrets.igdbClientID),
            URLQueryItem(name: "client_secret", value: Secrets.igdbClientSecret),
            URLQueryItem(name: "grant_type", value: "client_credentials"),
        ]
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // in the body and not in the address: addresses end up in logs
        request.httpBody = form.percentEncodedQuery.map { Data($0.utf8) }
        let answer: Token = try await HTTP.load(request)
        return answer.accessToken
    }
}

// MARK: - Answers

private extension IGDBClient {

    struct Token: Decodable { let accessToken: String }

    struct Game: Decodable {
        let id: Int
        let name: String
        let summary: String?
        let cover: Cover?
        /// seconds since 1970
        let firstReleaseDate: Int?
        /// critics and users together
        let totalRating: Double?
        let totalRatingCount: Int?
        /// how many people follow the game before its release
        let hypes: Int?
        let genres: [Genre]?
        let url: URL?

        struct Cover: Decodable { let imageId: String? }
        struct Genre: Decodable { let name: String }

        /// Followers stand in for ratings while a game isn't out yet
        var fame: Int { (totalRatingCount ?? 0) + (hypes ?? 0) }
    }
}
