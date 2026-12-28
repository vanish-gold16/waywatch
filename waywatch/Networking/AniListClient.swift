//
//  AniListClient.swift
//  waywatch
//
//  Anime and manga. No key needed; the limit is 30 requests a minute
//
import Foundation

struct AniListClient: MediaSource, PeopleSource {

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
              \(fields)
            }
          }
        }
        """

    /// Everything about a work that the app shows
    private static let fields = """
        title { english romaji } description(asHtml: false) averageScore startDate { year } genres coverImage { extraLarge }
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

    // MARK: - People

    /// The voices are Japanese: they are the ones the site knows for every anime
    private static let creditsQuery = """
        query ($id: Int) {
          Media(id: $id) {
            staff(sort: [RELEVANCE, ID], perPage: 25) { edges { role node { ...person } } }
            characters(sort: [ROLE, RELEVANCE], perPage: 15) {
              edges { node { name { full } } voiceActors(language: JAPANESE, sort: [RELEVANCE]) { ...person } }
            }
          }
        }
        fragment person on Staff { id name { full } image { large } }
        """

    func credits(of media: Media) async throws -> [Credit] {
        let answer: CreditsAnswer = try await HTTP.load(try request(Self.creditsQuery, variables: ["id": media.sourceId]))
        let work = answer.data.Media
        let makers = work.staff.edges.compactMap { edge in
            StaffRole(edge.role).map { (member: edge.node, role: $0) }
        }
        let voices = work.characters.edges.compactMap { edge in
            edge.voiceActors?.first.map { (member: $0, role: edge.node?.name.full) }
        }
        let ordered = makers.sorted { $0.role.place < $1.role.place }.map { (member: $0.member, role: String?.some($0.role.title)) }
        return (ordered + voices)
            .gatheringRoles(by: \.member.id, role: \.role)
            .map { credit in
                let member = credit.first.member
                return Credit(person: Person(sourceId: member.id, source: .aniList, name: member.name.full ?? "Unknown",
                                             photo: member.image?.photo), role: credit.role)
            }
    }

    /// The site gives 25 roles at a time, and one work often takes several of them. All the pages go into
    /// one request, because only 30 are allowed in a minute. Enough for everything that a director or a mangaka
    /// has made, and for the 200 best known roles of an actor
    private static let profileQuery = {
        let staff = { (name: String, type: String, pages: Int) in
            (1...pages).map { "\(name)\($0): staffMedia(type: \(type), sort: POPULARITY_DESC, page: \($0), perPage: 25) { edges { staffRole node { ...work } } }" }
        }
        let voices = (1...8).map {
            "voice\($0): characterMedia(sort: POPULARITY_DESC, page: \($0), perPage: 25) { edges { characterRole characters { name { full } } node { ...work } } }"
        }
        return """
            query ($id: Int) {
              Staff(id: $id) {
                description(asHtml: false)
                image { large }
                primaryOccupations
                dateOfBirth { year }
                dateOfDeath { year }
                \((staff("anime", "ANIME", 5) + staff("manga", "MANGA", 2) + voices).joined(separator: "\n"))
              }
            }
            fragment work on Media {
              id type format isAdult popularity
              \(fields)
            }
            """
    }()

    func profile(of person: Person) async throws -> PersonProfile {
        let request = try request(Self.profileQuery, variables: ["id": person.sourceId])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200 else { throw SourceError.badStatus(http.statusCode) }
        return try await Self.profile(from: data)
    }

    /// Two hundred works with descriptions in HTML take a while, and the screen doesn't have to wait for them
    @concurrent
    private static func profile(from data: Data) async throws -> PersonProfile {
        let staff = try JSONDecoder().decode(ProfileAnswer.self, from: data).data.Staff
        let made = staff.made.compactMap { edge in StaffRole(edge.staffRole).map { (item: edge.node, role: $0) } }
            .sorted { $0.role.place < $1.role.place }
            .map { (item: $0.item, role: String?.some($0.role.title)) }
        // a voice in the crowd is not worth a line
        let voiced = staff.voiced.filter { $0.characterRole != "BACKGROUND" }.map { edge in
            (item: edge.node, role: edge.characters?.compactMap { $0?.name.full }.joined(separator: ", "))
        }
        let works = (made + voiced)
            // the same rules as in the search
            .filter { $0.item.isAdult != true && $0.item.format != "NOVEL" && $0.item.format != "MUSIC" }
            .gatheringRoles(by: \.item.id, role: \.role)
            .sorted { ($0.first.item.popularity ?? 0) > ($1.first.item.popularity ?? 0) }
        let occupations = staff.primaryOccupations ?? []
        // an adaptation is better known than the manga, but a mangaka is asked about for the manga
        let types: [MediaType] = occupations.contains("Mangaka") ? [.manga, .anime] : [.anime, .manga]
        return PersonProfile(
            photo: staff.image?.photo,
            occupation: occupations.prefix(2).joined(separator: ", ").nonEmpty,
            born: staff.dateOfBirth?.year,
            died: staff.dateOfDeath?.year,
            overview: (staff.description ?? "").biography,
            shelves: types.compactMap { type in
                let own = works.filter { $0.first.item.type == name(of: type) }
                    .map { PersonWork(media: media(from: $0.first.item, type: type), role: $0.role) }
                return own.isEmpty ? nil : .init(type: type, works: own)
            }
        )
    }

    // MARK: - Requests

    private nonisolated static func name(of type: MediaType) -> String { type == .manga ? "MANGA" : "ANIME" }

    private func request(_ query: String, variables: some Encodable) throws -> URLRequest {
        var request = URLRequest(url: Self.url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(query: query, variables: variables))
        return request
    }

    private func load(type: MediaType, sort: String, page: Int, search: String?) async throws -> [Media] {
        // `search` stays out when there is none: an explicit null would be searched for
        let variables = ListVariables(type: Self.name(of: type), sort: [sort], page: page, search: search)
        let request = try request(Self.query, variables: variables)
        let answer: Answer = try await HTTP.load(request)
        return answer.data.Page.media.map { Self.media(from: $0, type: type) }
    }

    private nonisolated static func media(from item: Item, type: MediaType) -> Media {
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

// MARK: - Roles

/// What somebody did for an anime or a manga: "Story & Art (vols 1-41)", "Script (eps 17, 21)". The site names
/// everyone, down to the translators and those who drew one scene, and only the authors are kept
private nonisolated struct StaffRole {

    let title: String
    /// Among the others under a work
    let place: Int

    private static let authors = [
        "Story & Art", "Original Creator", "Original Story", "Story", "Art", "Illustration", "Original Character Design",
        "Director", "Chief Director", "Series Director", "Series Composition", "Screenplay", "Script", "Character Design",
    ]

    init?(_ role: String?) {
        let parts = (role ?? "").split(separator: "(", maxSplits: 1)
        guard let title = parts.first?.trimmingCharacters(in: .whitespaces),
              let place = Self.authors.firstIndex(of: title) else { return nil }
        // Many write a script for a few episodes. A long series changes its director after hundreds of them
        let isForSome = parts.count > 1 && parts[1].contains(/\b(eps?|OP|ED)\b/)
        if isForSome, !title.hasSuffix("Director") { return nil }
        self.title = title
        self.place = place
    }
}

private nonisolated extension String {
    /// The site writes in its own Markdown. Many begin with a line of links to other sites,
    /// and what gives a story away stands between `~!` and `!~`
    var biography: String {
        let text = replacing(/~!.*?!~/.dotMatchesNewlines(), with: "")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                let rest = line.replacing(/\[[^\]]*\]\([^)]*\)/, with: "")
                return rest.count == line.count || rest.contains { $0.isLetter }
            }
            .joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let plain = (try? AttributedString(markdown: text, options: options)).map { String($0.characters) }
        return (plain ?? text).strippingHTML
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

    struct CreditsAnswer: Decodable {
        let data: Content

        struct Content: Decodable { let Media: Work }
        struct Work: Decodable { let staff: Staff; let characters: Characters }
        struct Staff: Decodable { let edges: [Edge] }
        struct Edge: Decodable { let role: String?; let node: Member }
        struct Characters: Decodable { let edges: [Part] }
        struct Part: Decodable { let node: Character?; let voiceActors: [Member]? }
        struct Member: Decodable { let id: Int; let name: Name; let image: Portrait? }
    }

    nonisolated struct Name: Decodable, Sendable { let full: String? }
    nonisolated struct Portrait: Decodable, Sendable {
        let large: URL?

        /// Those without one get a picture that says "No image"
        var photo: URL? { large?.lastPathComponent == "default.jpg" ? nil : large }
    }
    nonisolated struct Character: Decodable, Sendable { let name: Name }

    nonisolated struct ProfileAnswer: Decodable, Sendable {
        let data: Content

        struct Content: Decodable { let Staff: Staff }

        struct Staff: Decodable {
            let description: String?
            let image: Portrait?
            let primaryOccupations: [String]?
            let dateOfBirth: Item.StartDate?
            let dateOfDeath: Item.StartDate?
            /// from all the pages, "anime1" and further
            let made: [Made]
            let voiced: [Voiced]

            private struct Page<Edge: Decodable>: Decodable { let edges: [Edge] }

            private struct Key: CodingKey {
                let stringValue: String
                var intValue: Int? { nil }
                init(stringValue: String) { self.stringValue = stringValue }
                init?(intValue: Int) { nil }
            }

            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: Key.self)
                func value<Value: Decodable>(_ name: String) throws -> Value? {
                    try container.decodeIfPresent(Value.self, forKey: Key(stringValue: name))
                }
                func edges<Edge: Decodable>(_ name: String) throws -> [Edge] {
                    try container.allKeys.filter { $0.stringValue.wholeMatch(of: /([a-z]+)\d/)?.1 == name[...] }
                        .sorted { $0.stringValue < $1.stringValue }
                        .flatMap { try container.decode(Page<Edge>.self, forKey: $0).edges }
                }
                description = try value("description")
                image = try value("image")
                primaryOccupations = try value("primaryOccupations")
                dateOfBirth = try value("dateOfBirth")
                dateOfDeath = try value("dateOfDeath")
                made = try edges("anime") + edges("manga")
                voiced = try edges("voice")
            }
        }

        struct Made: Decodable { let staffRole: String?; let node: Item }
        struct Voiced: Decodable { let characterRole: String?; let characters: [Character?]?; let node: Item }
    }

    nonisolated struct Item: Decodable, Sendable {
        let id: Int
        /// The next four come only with the works of a person. "ANIME" or "MANGA"
        let type: String?
        let format: String?
        let isAdult: Bool?
        /// how many have it on their lists
        let popularity: Int?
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
