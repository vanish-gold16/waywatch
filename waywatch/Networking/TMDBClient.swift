//
//  TMDBClient.swift
//  waywatch
//
//  Movies and shows. Anime is left out on purpose: it comes from AniList
//
import Foundation

struct TMDBClient: MediaSource, PeopleSource {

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

    // MARK: - People

    /// As many of the cast as anybody looks through
    private static let castSize = 20

    func credits(of media: Media) async throws -> [Credit] {
        // the plain credits of a show are only those of its last season
        let part = media.type == .movie ? "credits" : "aggregate_credits"
        let query = [URLQueryItem(name: "append_to_response", value: part)]
        let work: Staffed = try await HTTP.load(request("\(path(for: media.type))/\(media.sourceId)", query: query))
        guard let staff = work.credits ?? work.aggregateCredits else { return [] }

        let cast = staff.cast.prefix(Self.castSize).map { (member: $0, role: $0.character ?? $0.roles?.first?.character) }
        return (makers(of: work, staff: staff) + cast)
            .gatheringRoles(by: \.member.id, role: \.role)
            .map { Credit(person: person(from: $0.first.member), role: $0.role) }
    }

    /// A movie is made by its director and writers. A show has a creator, and when nobody is named,
    /// the two who have directed most of it
    private func makers(of work: Staffed, staff: Staffed.Staff) -> [(member: Staffed.Member, role: String?)] {
        if work.credits != nil {
            return Self.makerJobs.flatMap { job in
                staff.crew.filter { $0.job == job }.map { ($0, job) }
            }
        }
        if let creators = work.createdBy, !creators.isEmpty { return creators.map { ($0, "Creator") } }
        let directors = staff.crew.compactMap { member in
            member.jobs?.first { $0.job == "Director" }.map { (member: member, episodes: $0.episodeCount ?? 0) }
        }
        return directors.sorted { $0.episodes > $1.episodes }.prefix(2).map { ($0.member, "Director") }
    }

    func profile(of person: Person) async throws -> PersonProfile {
        let query = [URLQueryItem(name: "append_to_response", value: "combined_credits")]
        let answer: Profile = try await HTTP.load(request("person/\(person.sourceId)", query: query))
        let parts = answer.combinedCredits.cast.filter(\.isPart).map { (part: $0, role: $0.character) }
        // the jobs come in any order, and here a director is a director first
        let jobs = Self.madeJobs.flatMap { job in
            answer.combinedCredits.crew.filter { $0.isWork && $0.job == job }.map { (part: $0, role: $0.job) }
        }
        // what a person has made says more than a small part in it
        let works = (jobs + parts)
            .gatheringRoles(by: { "\($0.part.mediaType)-\($0.part.item.id)" }, role: \.role)
            // there is no better sign of how well a work is known than the number of votes
            .sorted { ($0.first.part.voteCount ?? 0) > ($1.first.part.voteCount ?? 0) }
        return PersonProfile(
            photo: answer.profilePath.map { Self.portraitURL.appending(path: "h632\($0)") },
            occupation: answer.knownForDepartment?.nonEmpty,
            born: answer.birthday?.leadingYear,
            died: answer.deathday?.leadingYear,
            overview: answer.biography ?? "",
            shelves: [MediaType.movie, .show].compactMap { type in
                let own = works.filter { $0.first.part.mediaType == path(for: type) }
                    .map { PersonWork(media: media(from: $0.first.part.item, type: type), role: $0.role) }
                return own.isEmpty ? nil : .init(type: type, works: own)
            }
        )
    }

    private func person(from member: Staffed.Member) -> Person {
        Person(sourceId: member.id, source: .tmdb, name: member.name,
               photo: member.profilePath.map { Self.portraitURL.appending(path: "w185\($0)") })
    }

    /// In the order they stand under a movie
    private static let makerJobs = [
        "Director", "Co-Director", "Writer", "Screenplay", "Story", "Original Story", "Novel", "Book", "Comic Book",
    ]

    /// The same for the works of a person: there a show has its creator among the crew
    private static let madeJobs = ["Creator"] + makerJobs

    private static let portraitURL = URL(string: "https://image.tmdb.org/t/p")!

    // MARK: - Requests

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

    /// `/movie/{id}` with `credits` or `/tv/{id}` with `aggregate_credits`
    struct Staffed: Decodable {
        /// only shows have it
        let createdBy: [Member]?
        let credits: Staff?
        let aggregateCredits: Staff?

        struct Staff: Decodable {
            let cast: [Member]
            let crew: [Member]
        }

        /// In a movie a person has one `character` or `job` and comes again for the next one.
        /// In a show all of them are gathered in `roles` and `jobs`
        struct Member: Decodable {
            let id: Int
            let name: String
            let profilePath: String?
            let character: String?
            let job: String?
            let roles: [Role]?
            let jobs: [Job]?

            struct Role: Decodable { let character: String? }
            struct Job: Decodable { let job: String?; let episodeCount: Int? }
        }
    }

    /// `/person/{id}` with `combined_credits`
    struct Profile: Decodable {
        let biography: String?
        let birthday: String?
        let deathday: String?
        /// "Acting", "Directing"
        let knownForDepartment: String?
        let profilePath: String?
        let combinedCredits: Credits

        struct Credits: Decodable {
            let cast: [Part]
            let crew: [Part]
        }

        /// A work the way the search sends it, and next to it what the person did there
        struct Part: Decodable {
            let item: Item
            /// "movie" or "tv"
            let mediaType: String
            let voteCount: Int?
            let character: String?
            let job: String?
            let episodeCount: Int?

            private enum Key: CodingKey { case mediaType, voteCount, character, job, episodeCount }

            init(from decoder: any Decoder) throws {
                item = try Item(from: decoder)
                let container = try decoder.container(keyedBy: Key.self)
                mediaType = try container.decode(String.self, forKey: .mediaType)
                voteCount = try container.decodeIfPresent(Int.self, forKey: .voteCount)
                character = try container.decodeIfPresent(String.self, forKey: .character)
                job = try container.decodeIfPresent(String.self, forKey: .job)
                episodeCount = try container.decodeIfPresent(Int.self, forKey: .episodeCount)
            }

            /// Not the news, talk shows and reality, where people are guests, and not what nobody has
            /// even brought a poster for. Anime is on AniList
            var isWork: Bool {
                item.posterPath != nil && !item.isAnime && Set(item.genreIds).isDisjoint(with: [10763, 10764, 10767])
            }

            /// A real part: not the person as they are, not old footage and not one evening in a long show
            var isPart: Bool {
                let role = (character ?? "").lowercased()
                let isStray = ["self", "himself", "herself", "themselves"].contains { role.words.contains($0) }
                    || role.contains("archive") || role.contains("uncredited")
                return isWork && !isStray && (mediaType == "movie" || episodeCount ?? 2 > 1)
            }
        }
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
