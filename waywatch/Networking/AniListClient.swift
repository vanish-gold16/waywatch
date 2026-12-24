//
//  AniListClient.swift
//  waywatch
//
//  Anime and manga. No key needed; the limit is 30 requests a minute
//
import Foundation

struct AniListClient: MediaSource {

    private static let url = URL(string: "https://graphql.anilist.co")!

    func search(_ query: String, type: MediaType) async throws -> [Media] {
        try await load(type: type, sort: "SEARCH_MATCH", page: 1, search: query)
    }

    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media] {
        try await load(type: type, sort: list == .popular ? "TRENDING_DESC" : "SCORE_DESC", page: page, search: nil)
    }

    /// Light novels are filed under manga and music videos under anime; neither belongs here
    private static let query = """
        query ($type: MediaType, $sort: [MediaSort], $page: Int, $search: String) {
          Page(page: $page, perPage: 25) {
            media(type: $type, sort: $sort, search: $search, isAdult: false, format_not_in: [NOVEL, MUSIC]) {
              id
              title { english romaji }
              description(asHtml: false)
              averageScore
              startDate { year }
              genres
              coverImage { extraLarge }
            }
          }
        }
        """

    func length(of media: Media) async throws -> MediaLength {
        let request = try request(Self.lengthQuery, variables: ["id": media.sourceId])
        let answer: LengthAnswer = try await HTTP.load(request)
        let work = answer.data.Media
        // the whole number is often known in advance, but only a part of the episodes is out
        return MediaLength(units: work.episodes ?? work.chapters,
                           released: work.nextAiringEpisode.map { $0.episode - 1 }, minutes: work.duration)
    }

    private static let lengthQuery = "query ($id: Int) { Media(id: $id) { episodes duration chapters nextAiringEpisode { episode } } }"

    /// The number on MyAnimeList, which other sites know too, and the names to look for there.
    /// The Japanese one goes first: translations differ from site to site
    func names(of id: Int) async throws -> (malId: Int?, titles: [String]) {
        let query = "query ($id: Int) { Media(id: $id) { idMal title { romaji english } } }"
        let answer: NamesAnswer = try await HTTP.load(try request(query, variables: ["id": id]))
        let work = answer.data.Media
        return (work.idMal, [work.title.romaji, work.title.english].compactMap(\.self))
    }

    private func request(_ query: String, variables: some Encodable) throws -> URLRequest {
        var request = URLRequest(url: Self.url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(query: query, variables: variables))
        return request
    }

    private func load(type: MediaType, sort: String, page: Int, search: String?) async throws -> [Media] {
        // `search` stays out when there is none: an explicit null would be searched for
        let variables = ListVariables(type: type == .manga ? "MANGA" : "ANIME", sort: [sort], page: page, search: search)
        let request = try request(Self.query, variables: variables)
        let answer: Answer = try await HTTP.load(request)
        return answer.data.Page.media.map { item in
            Media(
                sourceId: item.id,
                type: type,
                name: item.title.english ?? item.title.romaji ?? "Untitled",
                poster: item.coverImage?.extraLarge,
                overview: item.description?.strippingHTML ?? "",
                year: item.startDate?.year,
                rating: item.averageScore.map { Double($0) / 10 },
                genres: item.genres ?? []
            )
        }
    }
}

// MARK: - Request and answer

private extension AniListClient {

    struct Body<Variables: Encodable>: Encodable {
        let query: String
        let variables: Variables
    }

    struct ListVariables: Encodable {
        let type: String
        let sort: [String]
        let page: Int
        let search: String?
    }

    struct LengthAnswer: Decodable {
        let data: Content

        struct Content: Decodable { let Media: Work }
        /// anime has the first two, manga the last; an unfinished work has neither count
        struct Work: Decodable {
            let episodes: Int?
            let duration: Int?
            let chapters: Int?
            let nextAiringEpisode: NextEpisode?
        }
        struct NextEpisode: Decodable { let episode: Int }
    }

    struct NamesAnswer: Decodable {
        let data: Content

        struct Content: Decodable { let Media: Work }
        struct Work: Decodable { let idMal: Int?; let title: Item.Title }
    }

    struct Answer: Decodable {
        let data: Content

        struct Content: Decodable { let Page: ItemPage }
        struct ItemPage: Decodable { let media: [Item] }
    }

    struct Item: Decodable {
        let id: Int
        let title: Title
        let description: String?
        /// out of 100
        let averageScore: Int?
        let startDate: StartDate?
        let genres: [String]?
        let coverImage: Cover?

        struct Title: Decodable { let english: String?; let romaji: String? }
        struct StartDate: Decodable { let year: Int? }
        struct Cover: Decodable { let extraLarge: URL? }
    }
}
