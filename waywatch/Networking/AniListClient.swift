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

    private func load(type: MediaType, sort: String, page: Int, search: String?) async throws -> [Media] {
        var request = URLRequest(url: Self.url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // `search` stays out when there is none: an explicit null would be searched for
        request.httpBody = try JSONEncoder().encode(Body(
            query: Self.query,
            variables: .init(type: type == .manga ? "MANGA" : "ANIME", sort: [sort], page: page, search: search)
        ))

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

    struct Body: Encodable {
        let query: String
        let variables: Variables

        struct Variables: Encodable {
            let type: String
            let sort: [String]
            let page: Int
            let search: String?
        }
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
