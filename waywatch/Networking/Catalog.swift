//
//  Catalog.swift
//  waywatch
//
//  One entrance to all sources: picks the right one by the type of media
//
import Foundation

enum Catalog {

    private static func source(for type: MediaType) -> any MediaSource {
        switch type {
        case .movie, .show: TMDBClient()
        case .anime, .manga: AniListClient()
        case .game: IGDBClient()
        case .album: AppleMusicClient()
        case .comic: ComicVineClient()
        case .book: BookCatalog()
        }
    }

    static func search(_ query: String, type: MediaType) async throws -> [Media] {
        try await source(for: type).search(query, type: type)
    }

    static func length(of media: Media) async throws -> MediaLength {
        try await source(for: media.type).length(of: media)
    }

    static func details(of media: Media) async throws -> Media {
        try await source(for: media.type).details(of: media)
    }

    /// First pages are kept until the app is closed, so that moving between filters
    /// on the home screen doesn't use up the sources' limits
    private static var firstPages: [String: [Media]] = [:]

    static func list(_ list: CatalogList, type: MediaType, page: Int = 1, refresh: Bool = false) async throws -> [Media] {
        let key = "\(list.rawValue)-\(type.rawValue)"
        if page == 1, !refresh, let saved = firstPages[key] { return saved }

        let media = try await source(for: type).list(list, type: type, page: page)
        if page == 1 { firstPages[key] = media }
        return media
    }

    // MARK: - People

    /// Kept until the app is closed as well: from a person people go to a work and back
    private static var credits: [String: [Credit]] = [:]
    private static var profiles: [String: PersonProfile] = [:]
    private static var others: [String: [Person]] = [:]

    private static func people(of database: PeopleDatabase) -> any PeopleSource {
        switch database {
        case .tmdb: TMDBClient()
        case .aniList: AniListClient()
        case .igdb: IGDBClient()
        case .appleMusic: AppleMusicClient()
        case .openLibrary, .fantLab, .appleBooks: BookCatalog()
        case .comicVine: ComicVineClient()
        }
    }

    /// Empty for a work that no source with people knows
    static func credits(of media: Media) async throws -> [Credit] {
        guard !media.isOwn, let people = source(for: media.type) as? any PeopleSource else { return [] }
        if let saved = credits[media.id] { return saved }
        let found = try await people.credits(of: media)
        credits[media.id] = found
        return found
    }

    static func profile(of person: Person) async throws -> PersonProfile {
        if let saved = profiles[person.id] { return saved }
        let profile = try await people(of: person.source).profile(of: person)
        profiles[person.id] = profile
        return profile
    }

    /// The same person in the databases of other works
    static func others(like person: Person) async throws -> [Person] {
        if let saved = others[person.id] { return saved }
        let numbers = try await WikidataClient().numbers(of: person)
        var hasBooks = person.source.isOfBooks
        let found = [PeopleDatabase.tmdb, .aniList, .comicVine, .openLibrary, .fantLab, .appleMusic].compactMap { database -> Person? in
            guard database != person.source, let number = numbers[database], !(database.isOfBooks && hasBooks) else { return nil }
            hasBooks = hasBooks || database.isOfBooks
            return Person(sourceId: number, source: database, name: person.name)
        }
        others[person.id] = found
        return found
    }
}

// MARK: - Where the data comes from

extension Media {
    /// Known only from the user's file: no catalog has it, or nobody has looked for it yet
    var isOwn: Bool { sourceName == nil }

    /// nil for a movie or a book that only the user's file knows about, and so is the address
    var sourceName: String? {
        switch type {
        case .movie, .show: isOwnMovie ? nil : "TMDB"
        case .anime, .manga: "AniList"
        case .game: "IGDB"
        case .album: "Apple Music"
        case .comic: "Comic Vine"
        case .book: BookOrigin(sourceId: sourceId).site
        }
    }

    /// Page of the work on the site of its source
    var sourceURL: URL? {
        if let page { return page }
        let address: String? = switch type {
        case .movie: isOwnMovie ? nil : "https://www.themoviedb.org/movie/\(sourceId)"
        case .show: "https://www.themoviedb.org/tv/\(sourceId)"
        case .anime: "https://anilist.co/anime/\(sourceId)"
        case .manga: "https://anilist.co/manga/\(sourceId)"
        // games and comics carry their address in `page`, it can't be made from the id
        case .game: "https://www.igdb.com"
        case .comic: "https://comicvine.gamespot.com"
        case .album: "https://music.apple.com/album/\(sourceId)"
        case .book: BookOrigin(sourceId: sourceId).address
        }
        return address.flatMap { URL(string: $0) }
    }
}
