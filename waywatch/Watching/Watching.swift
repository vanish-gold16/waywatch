//
//  Watching.swift
//  waywatch
//
//  Watching anime inside the app. Like in Reading, everything that depends on a site lives
//  in this folder, and the switch below turns all of it off: with it on, the app is for
//  personal use only
//
import Foundation
import SwiftData

enum Watching {
    static let isEnabled = true

    static func isAvailable(for type: MediaType) -> Bool { isEnabled && type == .anime }

    /// Every site has its own player
    static func play(_ episode: Episode, at second: Double = 0, in episodes: [Episode], of item: LibraryItem,
                     isVisit: Bool = false, context: ModelContext) {
        guard let release = item.release else { return }
        // a picture in picture can still be on, whatever comes next
        Player.shared.close()
        let sitting = Sitting(episode, at: second, in: episodes, of: item, on: release, isVisit: isVisit, context: context)
        switch release.site {
        case .aniLibria: Player.shared.open(sitting)
        case .animeLib: EmbeddedPlayer.open(sitting)
        }
    }

    // MARK: - Finding a work

    /// Looks for the work on the sites, together with its episodes. The best one goes first
    static func findBest(for item: LibraryItem) async throws -> [ReleaseLink] {
        let names = try await AniListClient().names(of: item.sourceId)
        var found: [ReleaseLink] = []
        var most = -1
        var failure: (any Error)?
        for site in WatchingSite.allCases {
            do {
                guard let (link, count) = try await find(item, called: names, on: site) else { continue }
                found.insert(link, at: count > most ? 0 : found.endIndex)
                most = max(most, count)
                // the sites stand in the order of preference: while the first one has everything,
                // there is no need for the next
                if let expected = item.episodesExpected, count >= expected { break }
            } catch {
                // one of them can be down
                failure = error
            }
        }
        if found.isEmpty, let failure { throw failure }
        return found
    }

    static func find(_ item: LibraryItem, on site: WatchingSite) async throws -> ReleaseLink? {
        try await find(item, called: AniListClient().names(of: item.sourceId), on: site)?.link
    }

    /// The sites know the number of a work on AniList or on MyAnimeList, so a match by it is
    /// certain. nil when there is nothing with this number
    private static func find(_ item: LibraryItem, called names: (malId: Int?, titles: [String]),
                             on site: WatchingSite) async throws -> (link: ReleaseLink, count: Int)? {
        for name in names.titles {
            let release = try await site.source.search(name).first {
                $0.aniListId == item.sourceId || ($0.malId != nil && $0.malId == names.malId)
            }
            guard let release else { continue }
            let link = ReleaseLink(site: site, id: release.id)
            let episodes = try await site.source.episodes(of: release.id)
            try WatchingStore.save(episodes, of: link)
            return (link, episodes.count)
        }
        return nil
    }
}

/// Where the episodes come from. The better one goes first
enum WatchingSite: String, Codable, CaseIterable, Identifiable {
    /// Its own videos, without adverts and good for downloading, but many series stop halfway
    case aniLibria
    /// Nearly everything, but only online and in the player of Kodik
    case animeLib

    var id: Self { self }

    var title: String {
        switch self {
        case .aniLibria: "AniLibria"
        case .animeLib: "AnimeLib"
        }
    }

    var canDownload: Bool { self == .aniLibria }

    var source: any EpisodeSource {
        switch self {
        case .aniLibria: AniLibriaClient.shared
        case .animeLib: AnimeLibClient()
        }
    }
}

protocol EpisodeSource {
    func search(_ query: String) async throws -> [Release]
    func episodes(of release: Int) async throws -> [Episode]
    func cover(at url: URL) async throws -> Data
}

/// Not every site gives its covers away
extension EpisodeSource {
    func cover(at url: URL) async throws -> Data { throw URLError(.unsupportedURL) }
}

/// A title on one of the sites; both count them from one
struct ReleaseLink: Hashable {
    let site: WatchingSite
    let id: Int
}

/// A title on the site, before it is linked to a work from the library
struct Release: Identifiable, Hashable {
    let id: Int
    let name: String
    /// in the language of the site
    let localName: String?
    /// "TV", "MOVIE"
    let kind: String?
    let year: Int?
    let episodeCount: Int?
    let aniListId: Int?
    let malId: Int?
    let cover: URL?
}

struct Episode: Codable, Identifiable, Hashable {

    /// Seconds from the beginning
    struct Span: Codable, Hashable {
        let start: Double
        let end: Double
    }

    let id: String
    /// can be 10.5
    let number: Double
    let name: String?
    let seconds: Double?
    /// "Filler", when the site says so
    let note: String?
    let opening: Span?
    let ending: Span?
    /// by the height of the picture; empty when the site keeps the addresses to itself
    let streams: [Int: URL]
    /// only in the user's own files of a show, where the numbers begin anew in every season
    var season: Int? = nil

    var title: String { season.map { "S\($0) E\(shortNumber)" } ?? "Episode \(shortNumber)" }

    /// For a list that says the season by itself
    var titleInSeason: String { "Episode \(shortNumber)" }

    private var shortNumber: String { number.formatted(.number.locale(.interface)) }

    /// The wanted quality, or the closest one below it; old series have no 1080p
    func stream(for quality: VideoQuality) -> URL? {
        let heights = streams.keys.sorted()
        return (heights.last { $0 <= quality.rawValue } ?? heights.first).flatMap { streams[$0] }
    }
}

/// A dub or subtitles, on the sites that have several for every episode
struct Translation: Identifiable, Hashable {

    /// The team picked last, for the titles where nobody has been picked yet
    static let usualKey = "usualTranslation"

    let id: Int
    /// "Studio Band", "Crunchyroll.Subtitles"
    let team: String
    let isSubtitles: Bool
    let views: Int
    /// the page of the player with this episode
    let player: URL

    var title: String { team.replacing(".Subtitles", with: "") }
}

enum VideoQuality: Int, CaseIterable, Identifiable {
    case low = 480, medium = 720, high = 1080

    static let key = "videoQuality"
    /// On a screen of a phone the highest one costs twice the space for little difference
    static let usual = Self.medium
    static var current: Self { Self(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .usual }

    var id: Int { rawValue }
    var title: String { "\(rawValue)p" }

    /// Megabytes, for an episode of 24 minutes
    var usualSize: Int {
        switch self {
        case .low: 140
        case .medium: 300
        case .high: 650
        }
    }
}
