//
//  AnimeLibClient.swift
//  waywatch
//
//  AnimeLib: nearly every title in nearly every translation. The videos are not its own:
//  the site shows them through the player of Kodik, and so does the app, see `EmbeddedPlayer`
//
import Foundation

struct AnimeLibClient: EpisodeSource {

    private let api = LibSocial.animeLib

    func search(_ query: String) async throws -> [Release] {
        let titles: [TitleAnswer] = try await api.load("anime", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "site_id[]", value: String(api.siteId)),
        ])
        return titles.map { title in
            Release(
                id: title.id,
                name: title.engName?.nonEmpty ?? title.name,
                localName: title.rusName?.nonEmpty,
                kind: title.type?.label,
                // "02 октября 2011 г."
                year: title.releaseDateString.flatMap { $0.firstMatch(of: /\d{4}/) }.flatMap { Int($0.output) },
                episodeCount: nil,
                aniListId: title.anilistId,
                // "https://shikimori.io/animes/5114": Shikimori counts like MyAnimeList
                malId: title.shikimoriHref.flatMap { $0.firstMatch(of: #/animes/\D?(\d+)/#) }.flatMap { Int($0.1) },
                // the site gives its pictures only to its own pages
                cover: nil
            )
        }
    }

    func episodes(of release: Int) async throws -> [Episode] {
        let episodes: [EpisodeAnswer] = try await api.load("episodes", query: [URLQueryItem(name: "anime_id", value: String(release))])
        // Specials stand behind the last episode and count from one again.
        // On AniList they are works of their own
        return episodes.filter { $0.season != "10000" }.compactMap { episode in
            guard let number = Double(episode.number) else { return nil }
            return Episode(id: String(episode.id), number: number, name: episode.name?.nonEmpty, seconds: nil,
                           note: Self.notes[episode.status?.id ?? ""], opening: nil, ending: nil, streams: [:])
        }
        .sorted { $0.number < $1.number }
    }

    /// Worth knowing before watching: a long series can be filler by a third
    private static let notes = ["filler": "Filler", "recap": "Recap", "special": "Special"]

    /// The most watched first
    func translations(of episode: Episode) async throws -> [Translation] {
        let answer: PlayersAnswer = try await api.load("episodes/\(episode.id)")
        return (answer.players ?? []).compactMap { player -> Translation? in
            // "//kodikplayer.com/seria/…"
            guard let team = player.team?.name, let src = player.src, let url = URL(string: src.hasPrefix("//") ? "https:" + src : src),
                  url.scheme == "https" else { return nil }
            return Translation(id: player.id, team: team, isSubtitles: player.translationType?.id == 1,
                               views: player.views ?? 0, player: url)
        }
        .sorted { $0.views > $1.views }
    }
}

// MARK: - Answers

private extension AnimeLibClient {

    struct TitleAnswer: Decodable {
        let id: Int
        let name: String
        let rusName: String?
        let engName: String?
        let type: Label?
        let releaseDateString: String?
        /// missing from some titles, then the next one helps
        let anilistId: Int?
        let shikimoriHref: String?

        struct Label: Decodable { let label: String }
    }

    struct EpisodeAnswer: Decodable {
        let id: Int
        /// can be "170.5"
        let number: String
        let season: String?
        let name: String?
        let status: Status?

        struct Status: Decodable { let id: String? }
    }

    struct PlayersAnswer: Decodable {
        let players: [Player]?

        struct Player: Decodable {
            let id: Int
            let team: Team?
            let translationType: Kind?
            let views: Int?
            let src: String?
        }
        struct Team: Decodable { let name: String }
        struct Kind: Decodable { let id: Int }
    }
}
