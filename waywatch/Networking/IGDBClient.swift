//
//  IGDBClient.swift
//  waywatch
//
//  Games. IGDB belongs to Twitch, so the keys come from https://dev.twitch.tv/console/apps
//  The limit is 4 requests a second
//
import Foundation

struct IGDBClient: MediaSource, PeopleSource {

    private static let api = URL(string: "https://api.igdb.com/v4/")!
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

    // MARK: - Studios

    /// Nobody by name: IGDB closed its list of people
    func credits(of media: Media) async throws -> [Credit] {
        let fields = "involved_companies.developer,involved_companies.company.name,"
            + "involved_companies.company.logo.image_id,involved_companies.company.url"
        let found: [Made] = try await load("games", "fields \(fields); where id = \(media.sourceId);")
        let studios = found.first?.involvedCompanies?.filter { $0.developer == true }.compactMap(\.company) ?? []
        return studios.unique(by: \.id).map { studio in
            Credit(person: Person(sourceId: studio.id, source: .igdb, name: studio.name ?? "",
                                  photo: studio.logoURL(size: "logo_med"), page: studio.url), role: nil)
        }
    }

    func profile(of person: Person) async throws -> PersonProfile {
        let id = person.sourceId
        async let companies: [Company] = load("companies", "fields name,description,start_date,logo.image_id,url; where id = \(id);")
        // the two conditions can be met by two different companies, so what the studio has only published comes as well.
        // `involved_companies` would know the difference, but it doesn't sort by what is inside a game
        async let found: [Game] = load("games", """
            fields \(Self.fields),involved_companies.developer,involved_companies.company.name; \
            where \(Self.isGame) & involved_companies.company = \(id) & involved_companies.developer = true; \
            sort total_rating_count desc; limit 500;
            """)
        let games = try await found.filter { game in
            game.cover != nil && game.involvedCompanies?.contains { $0.company?.id == id && $0.developer == true } == true
        }
        let company = try await companies.first
        let works = games.sorted { $0.fame > $1.fame }.map { PersonWork(media: media(from: $0), role: nil) }
        return PersonProfile(
            photo: company?.logoURL(size: "720p"),
            born: company?.startDate.map { Self.year(of: $0) },
            overview: company?.description ?? "",
            shelves: works.isEmpty ? [] : [.init(type: .game, works: works)]
        )
    }

    // MARK: - Requests

    private static let fields = "name,summary,cover.image_id,first_release_date,total_rating,total_rating_count,hypes,genres.name,url"

    private func load(_ query: String) async throws -> [Game] {
        try await load("games", "fields \(Self.fields); \(query)")
    }

    private func load<Answer: Decodable>(_ path: String, _ query: String) async throws -> Answer {
        var request = URLRequest(url: Self.api.appending(path: path))
        request.httpMethod = "POST"
        request.setValue(Secrets.igdbClientID, forHTTPHeaderField: "Client-ID")
        request.setValue("Bearer \(try await Self.accessToken())", forHTTPHeaderField: "Authorization")
        request.httpBody = Data(query.utf8)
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
        /// asked for only in the list of a studio
        let involvedCompanies: [Involved]?

        struct Cover: Decodable { let imageId: String? }
        struct Genre: Decodable { let name: String }

        /// Followers stand in for ratings while a game isn't out yet
        var fame: Int { (totalRatingCount ?? 0) + (hypes ?? 0) }
    }

    /// Who made a game, and nothing else about it
    struct Made: Decodable { let involvedCompanies: [Involved]? }

    /// One company can be here twice, as the developer and as the publisher
    struct Involved: Decodable {
        let developer: Bool?
        let company: Company?
    }

    struct Company: Decodable {
        let id: Int
        let name: String?
        let description: String?
        /// seconds since 1970, and below zero for Nintendo
        let startDate: Int?
        let logo: Game.Cover?
        let url: URL?

        /// PNG and not JPEG: there everything see-through turns black, and black letters are lost in it.
        /// The size is "logo_med" or, for a large one, "720p"; "logo_med_2x" cuts off the ends of a long logo
        func logoURL(size: String) -> URL? {
            logo?.imageId.flatMap { URL(string: "https://images.igdb.com/igdb/image/upload/t_\(size)/\($0).png") }
        }
    }
}
