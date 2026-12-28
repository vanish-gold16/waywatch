//
//  ComicVineClient.swift
//  waywatch
//
//  Comics. Comic Vine counts by volumes: a volume is one run of a title, from its first issue
//  to the last. The key comes from https://comicvine.gamespot.com/api/ and is for
//  non-commercial use, 200 requests an hour
//
import Foundation

struct ComicVineClient: MediaSource, PeopleSource {

    private static let api = URL(string: "https://comicvine.gamespot.com/api/")!
    private static let guest = Guest()
    /// Several requests in one second already look like an attack from there
    private static var turn = Turn(every: .seconds(1))

    private static let pageSize = 20

    /// The search looks for the words of the query, but a part of the titles never gets into its
    /// answer: the very first "Hellboy" is one of them. The filter knows all the titles, but finds
    /// a name only when it is written exactly like that
    func search(_ query: String, type: MediaType) async throws -> [Media] {
        // a comma or a bar would end the filter
        async let named = volumes(from: "volumes", query: ["filter": "name:" + query.prefix { !",|".contains($0) }])
        let found = try await volumes(from: "search", query: ["query": query, "resources": "volume"])
        // the filter only adds to the search, so its failure is not worth an error
        return await Self.ranked(found + ((try? await named) ?? []), for: query).map(media)
    }

    /// The database is about comics of all countries, and most of an answer is translations. They go
    /// below the originals. A series goes above the books it was collected in, and the first edition
    /// of a book above the later ones
    @concurrent
    private static func ranked(_ volumes: [Volume], for query: String) async -> [Volume] {
        var seen: Set<Int> = []
        let volumes = volumes.filter { seen.insert($0.id).inserted }
        let asked = query.words.filter { $0 != "the" }
        func rank(of volume: Volume) -> (Int, Int, Int) {
            let own = volume.title.words.filter { $0 != "the" }
            // "Spider-Man" has to be found by "Spiderman" too
            let joined = volume.title.replacing("-", with: "").words
            guard asked.allSatisfy({ own.contains($0) || joined.contains($0) }) else { return (0, 0, 0) }
            var points = 1
            if own.joined() == asked.joined() { points += 1 }
            if originals.contains(volume.publisher?.name ?? "") { points += 2 }
            return (points, volume.countOfIssues ?? 0, -(volume.year ?? .max))
        }
        return volumes.map { (volume: $0, rank: rank(of: $0)) }.sorted { $0.rank > $1.rank }.map(\.volume)
    }

    func list(_ list: CatalogList, type: MediaType, page: Int) async throws -> [Media] {
        // Comic Vine doesn't say what is popular, so the list is our own
        let ids = Self.wellKnown.dropFirst((page - 1) * Self.pageSize).prefix(Self.pageSize)
        guard list == .popular, !ids.isEmpty else { return [] }
        let filter = "id:" + ids.map(String.init).joined(separator: "|")
        let volumes = try await volumes(from: "volumes", query: ["filter": filter])
        let found = Dictionary(volumes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { found[$0] }.map(media)
    }

    /// The last issue tells whether the volume is over: nobody marks that in the database
    func length(of media: Media) async throws -> MediaLength {
        let answer: Answer<[Issue]> = try await load("issues", query: [
            "filter": "volume:\(media.sourceId)", "sort": "cover_date:desc", "limit": "1", "field_list": "cover_date",
        ])
        guard let count = answer.numberOfTotalResults.nonZero else { return MediaLength() }
        let year = Calendar.current.component(.year, from: .now)
        let isOver = answer.results.first?.coverDate?.leadingYear.map { $0 < year - 1 } ?? false
        return isOver ? MediaLength(units: count) : MediaLength(released: count)
    }

    // MARK: - People

    /// A long series has had dozens of artists, and this many is enough to look through
    private static let creditLimit = 10

    /// A volume knows its people and how many issues each has made, but not what they did there. That is written
    /// in the issues, and the first and the last of them name both those who began and those who have stayed.
    /// Of all the trades only the writers and the artists are taken
    func credits(of media: Media) async throws -> [Credit] {
        let answer: Answer<Staffed> = try await load("volume/4050-\(media.sourceId)", query: [
            "field_list": "people,first_issue,last_issue,issues",
        ])
        let volume = answer.results
        var staff: [Member] = []
        var failure: (any Error)?
        for id in [volume.firstIssue?.id, volume.lastIssue?.id].compactMap(\.self).unique(by: \.self) {
            do { staff += try await self.staff(of: id) } catch { failure = error }
        }
        // those who have been found are better than nobody
        if staff.isEmpty, let failure { throw failure }
        // "Lucky Luke" was begun and is continued without Goscinny, who wrote more than a half of it
        let issues = volume.issues ?? []
        let isSomebodyMissing = (volume.people ?? []).contains { person in
            (person.count ?? 0) * 3 >= issues.count && !staff.contains { $0.id == person.id }
        }
        if isSomebodyMissing, issues.count > 2 {
            staff += (try? await self.staff(of: issues[issues.count / 2].id)) ?? []
        }

        let counts = Dictionary((volume.people ?? []).map { ($0.id, $0.count ?? 0) }, uniquingKeysWith: max)
        let makers = Trade.allCases.flatMap { trade in staff.filter { trade.isIn($0.role) }.map { (member: $0, trade: trade) } }
            .gatheringRoles(by: \.member.id, role: \.trade.title)
            .enumerated()
            // of two who have made the same number of issues the writer goes first
            .sorted { (counts[$0.element.first.member.id] ?? 0, -$0.offset) > (counts[$1.element.first.member.id] ?? 0, -$1.offset) }
            .prefix(Self.creditLimit)
            .map(\.element)

        // people without portraits are better than nobody
        let portraits = (try? await portraits(of: makers.map(\.first.member.id))) ?? [:]
        return makers.map { maker in
            let member = maker.first.member
            return Credit(person: Person(sourceId: member.id, source: .comicVine, name: member.name ?? "",
                                         photo: portraits[member.id], page: member.siteDetailUrl), role: maker.role)
        }
    }

    private func staff(of issue: Int) async throws -> [Member] {
        let answer: Answer<Issue> = try await load("issue/4000-\(issue)", query: ["field_list": "person_credits"])
        return answer.results.personCredits ?? []
    }

    private func portraits(of ids: [Int]) async throws -> [Int: URL] {
        guard !ids.isEmpty else { return [:] }
        let people: Answer<[Creator]> = try await load("people", query: [
            "filter": "id:" + ids.map(String.init).joined(separator: "|"), "field_list": "id,image",
        ])
        return Dictionary(people.results.compactMap { person in person.photo.map { (person.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    func profile(of person: Person) async throws -> PersonProfile {
        let answer: Answer<Creator> = try await load("person/4040-\(person.sourceId)", query: [
            "field_list": "id,image,birth,death,deck,description,volume_credits,issues",
        ])
        let creator = answer.results
        let made = await Self.issuesMade(by: creator)
        let ids = Self.candidates(from: creator.volumeCredits ?? [], made: made)
        let volumes = ids.isEmpty ? [] : try await volumes(from: "volumes", query: ["filter": "id:" + ids.map(String.init).joined(separator: "|")])
        let works = Self.sorted(volumes, made: made).map { PersonWork(media: media(from: $0), role: nil) }
        return PersonProfile(
            photo: creator.photo,
            born: creator.birth?.year,
            died: creator.death?.year,
            overview: creator.description?.beginning.nonEmpty ?? creator.deck ?? "",
            shelves: works.isEmpty ? [] : [.init(type: .comic, works: works)]
        )
    }

    /// How many issues a person has made in every series, by the name of the series in its address. An issue doesn't
    /// say what series it is from, but its address does: "the-walking-dead-deluxe-151-call-to-arms"
    @concurrent
    private static func issuesMade(by creator: Creator) async -> [String: Int] {
        let series = Set((creator.volumeCredits ?? []).compactMap(\.slug))
        var made: [String: Int] = [:]
        for issue in creator.issues ?? [] {
            var slug = issue.slug?[...] ?? ""
            while let dash = slug.lastIndex(of: "-") {
                slug = slug[..<dash]
                if series.contains(String(slug)) {
                    made[String(slug), default: 0] += 1
                    break
                }
            }
        }
        return made
    }

    /// Hundreds of volumes are a request for every hundred of them, so only one hundred is asked for: the well-known,
    /// and then those where the person has made the most
    private static func candidates(from volumes: [Reference], made: [String: Int]) -> [Int] {
        func rank(of volume: Reference) -> (Int, Int, Int) {
            (wellKnown.contains(volume.id) ? 1 : 0, made[volume.slug ?? ""] ?? 0, -volume.id)
        }
        return volumes.map { (id: $0.id, rank: rank(of: $0)) }.sorted { $0.rank > $1.rank }.prefix(100).map(\.id)
    }

    /// The well-known go first, but only where the person has made a tenth at least: one story in "Batman" says
    /// nothing about its writer. Then go the rest by the number of issues. Translations are left out,
    /// unless there is nothing else
    private static func sorted(_ volumes: [Volume], made: [String: Int]) -> [Volume] {
        let own = volumes.filter { originals.contains($0.publisher?.name ?? "") }
        var left = made
        // all runs of "Daredevil" have one name in the address, and the issues are given out from the oldest run on
        let counted = (own.isEmpty ? volumes : own)
            .sorted { (wellKnown.contains($0.id) ? 0 : 1, $0.year ?? .max, $0.id) < (wellKnown.contains($1.id) ? 0 : 1, $1.year ?? .max, $1.id) }
            .map { volume in
                let slug = volume.siteDetailUrl?.slug ?? ""
                let issues = min(left[slug] ?? 0, volume.countOfIssues ?? 0)
                left[slug]? -= issues
                let isKnown = issues * 10 >= volume.countOfIssues ?? 0
                return (volume: volume, issues: issues, place: isKnown ? wellKnown.firstIndex(of: volume.id) ?? .max : .max)
            }
        return counted.sorted { ($0.place, -$0.issues) < ($1.place, -$1.issues) }
            .map(\.volume)
            // the same series as a book, under the same name and from the same year
            .unique { [$0.title.lowercased(), $0.startYear, $0.publisher?.name] }
    }

    // MARK: - Requests

    private func volumes(from path: String, query: [String: String]) async throws -> [Volume] {
        let query = query.merging(["limit": "100", "field_list": Self.fields]) { $1 }
        return try await load(path, query: query).results
    }

    private static let fields = "id,name,start_year,publisher,count_of_issues,deck,description,image,site_detail_url"

    private func load<Results>(_ path: String, query: [String: String]) async throws -> Answer<Results> {
        guard !Secrets.comicVineKey.isEmpty else { throw SourceError.missingKey("Comic Vine") }
        // the key can only go into the address, so the address must never be shown or logged
        let items = query.merging(["api_key": Secrets.comicVineKey, "format": "json"]) { $1 }
        let url = Self.api.appending(path: path + "/", directoryHint: .isDirectory)
            .appending(queryItems: items.map { URLQueryItem(name: $0.key, value: $0.value) })
        do {
            return try await Self.decode(send(URLRequest(url: url)))
        } catch SourceError.badStatus(401) {
            throw SourceError.wrongKey("Comic Vine")
        }
    }

    /// The people of one comic take five requests, and a single one lost on the way used to cost all of them.
    /// So it is sent once more, in its turn, but never when the site itself has asked to slow down
    private func send(_ request: URLRequest) async throws -> Data {
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        do {
            return try await Self.guest.send(request)
        } catch URLError.networkConnectionLost, SourceError.badStatus(500...) {
            try await Task.sleep(until: Self.turn.take(), clock: .continuous)
            return try await Self.guest.send(request)
        }
    }

    /// A hundred articles in HTML take a while, and the screen doesn't have to wait for them
    @concurrent
    private static func decode<Results>(_ data: Data) async throws -> Answer<Results> {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Answer<Results>.self, from: data)
    }

    private func media(from volume: Volume) -> Media {
        Media(
            sourceId: volume.id,
            type: .comic,
            name: volume.title,
            creator: volume.publisher?.name?.nonEmpty,
            poster: volume.image?.mediumUrl,
            overview: volume.overview,
            year: volume.year,
            page: volume.siteDetailUrl
        )
    }

    /// The comics that most Wikipedias write about, in this order: the original volume of each.
    /// Counted in Wikidata in December 2026
    private static let wellKnown = [
        21843, 74147, 32180, 3622, 4034, 40757, 18487, 18166, 4207, 3593, 5388, 5114, 2127, 4937, 27144, 40586, 19967,
        18058, 25478, 26644, 126664, 6811, 51195, 5516, 18023, 7257, 6569, 40719, 5989, 5845, 3659, 59696, 31487, 3352,
        4691, 26681, 19156, 9419, 6822, 40442, 31638, 7300, 3441, 17993, 19752, 4596, 17988, 796, 4008, 2133, 10943,
        21952, 46568, 9723, 18033, 18011, 21712, 17983, 20680, 39997, 20701, 22279, 28361, 5753, 10941, 2103, 7506,
        18139, 26266, 10379, 9221, 18438, 18006, 23571, 18814, 32561, 20281, 9958, 1497, 26891, 30319, 2007, 4720,
        18164, 6312, 4605, 18053, 18962, 53919, 104775, 10938, 74863, 86223, 2582, 5271, 3111, 18364, 2576, 26076, 3611,
        77407, 71032, 9452, 72915, 18880, 3793, 4976, 11266, 65344, 89627, 25959,
    ]

    /// Publishers of comics of their own, as Comic Vine spells them. The rest mostly translate
    private nonisolated static let originals: Set = [
        "1First Comics", "AWA Studios", "Aardvark", "Aftershock Comics", "Ahoy Comics", "Antarctic Press", "Archie Comics",
        "Avatar Press", "Black Mask Studios", "Bongo", "Boom! Studios", "Cartoon Books", "Casterman", "Chaos! Comics",
        "Comico", "Crossgen", "DC Comics", "DMG/Valiant Entertainment", "Dargaud", "Dark Horse Comics", "Disney",
        "Drawn & Quarterly", "Dupuis", "Dynamite Entertainment", "EC", "Eclipse", "Fantagraphics", "Fleetway",
        "Fox Atomic Comics", "Hachette", "Harris Comics", "Heavy Metal", "Humanoids", "IDW Publishing", "Image",
        "Kitchen Sink", "L'Association", "Le Lombard", "Les Editions Albert René", "Les Humanoïdes Associés",
        "Lion Forge Comics", "Lucky Comics", "Mad Love Publishing", "Malibu", "Marvel", "Mirage", "NBM", "Oni Press",
        "Pantheon Books", "Radical Publishing", "Rebellion", "SLG Publishing", "Scout Comics", "Sergio Bonelli Editore",
        "Soleil", "Top Cow Productions", "Top Shelf", "Topps Comics", "Valiant/Acclaim", "Vault Comics", "Viper Comics",
        "Warp Graphics", "WildStorm Productions", "Zenescope Entertainment",
    ]
}

private nonisolated extension URL {
    /// "x-men-unlimited" in ".../x-men-unlimited/4050-10745/"
    var slug: String? { pathComponents.dropFirst().first }
}

// MARK: - Answers

private extension ComicVineClient {

    nonisolated struct Answer<Results: Decodable & Sendable>: Decodable, Sendable {
        let numberOfTotalResults: Int
        let results: Results
    }

    nonisolated struct Volume: Decodable, Sendable {
        let id: Int
        let name: String?
        /// a text, and now and then not only a year
        let startYear: String?
        let publisher: Publisher?
        let countOfIssues: Int?
        /// one line
        let deck: String?
        let description: Article?
        let image: Picture?
        let siteDetailUrl: URL?

        struct Publisher: Decodable { let name: String? }

        /// Comes in HTML. Only the beginning is kept: after it come lists of editions and authors
        struct Article: Decodable {
            let beginning: String

            init(from decoder: any Decoder) throws {
                let html = try decoder.singleValueContainer().decode(String.self)
                // many begin with an old advertisement or with the heading "Overview"
                let opening = /(\s|<\/?p>|<br\b[^>]*>|<figure\b.*?<\/figure>|<h\d\b.*?<\/h\d>)*/.dotMatchesNewlines()
                let text = html.trimmingPrefix(opening)
                    .split(separator: /<(h\d|ul|ol|table)\b/, maxSplits: 1, omittingEmptySubsequences: false)[0]
                beginning = String(text.replacing(/<figure\b.*?<\/figure>/.dotMatchesNewlines(), with: ""))
                    .strippingHTML.replacing(/[ ]{2,}/, with: " ")
            }
        }

        /// Some names end with a space
        var title: String { name?.trimmingCharacters(in: .whitespaces).nonEmpty ?? "Untitled" }

        var year: Int? { startYear.flatMap { Int($0.prefix(4)) } }

        var overview: String { description?.beginning.nonEmpty ?? deck ?? "" }
    }

    nonisolated struct Issue: Decodable, Sendable {
        /// "2012-05-01"
        let coverDate: String?
        /// only in an issue asked for on its own
        let personCredits: [Member]?
    }

    nonisolated struct Picture: Decodable { let mediumUrl: URL? }

    /// `/volume/{id}`
    nonisolated struct Staffed: Decodable, Sendable {
        let people: [Member]?
        let firstIssue: Reference?
        let lastIssue: Reference?
        /// all of them, mostly in their order
        let issues: [Reference]?
    }

    nonisolated struct Member: Decodable, Sendable {
        let id: Int
        let name: String?
        let siteDetailUrl: URL?
        /// In an issue: "writer, penciler, cover"
        let role: String?
        /// In a volume: how many of its issues the person has made
        let count: Int?
    }

    /// An issue or a volume in the list of another answer
    nonisolated struct Reference: Decodable, Sendable {
        let id: Int
        let siteDetailUrl: URL?

        var slug: String? { siteDetailUrl?.slug }
    }

    /// `/person/{id}`, and also `/people` with only the pictures
    nonisolated struct Creator: Decodable, Sendable {
        let id: Int
        let image: Picture?
        let birth: Day?
        let death: Day?
        /// one line
        let deck: String?
        let description: Volume.Article?
        let volumeCredits: [Reference]?
        let issues: [Reference]?

        /// Those without a portrait have a grey picture instead
        var photo: URL? { image?.mediumUrl.flatMap { $0.lastPathComponent.contains("blank") ? nil : $0 } }

        /// A birth is a text, "1922-12-28 00:00:00", and a death has the same text inside
        struct Day: Decodable {
            let year: Int?

            private enum Key: CodingKey { case date }

            init(from decoder: any Decoder) throws {
                let text = (try? decoder.singleValueContainer().decode(String.self))
                    ?? (try? decoder.container(keyedBy: Key.self).decode(String.self, forKey: .date))
                year = text?.leadingYear?.nonZero
            }
        }
    }

    /// What people do in a comic, out of a dozen trades
    nonisolated enum Trade: CaseIterable {
        case writer
        case artist

        var title: String { self == .writer ? "Writer" : "Artist" }

        func isIn(_ roles: String?) -> Bool {
            let names: Set = self == .writer ? ["writer", "plotter", "scripter"] : ["artist", "penciler", "penciller"]
            return (roles ?? "").split(separator: ",").contains { names.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
        }
    }
}
