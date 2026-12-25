//
//  EpisodeNames.swift
//  waywatch
//
//  What the episodes in the user's own files are called. The files rarely say it, but the catalog of shows does
//
import Foundation

@Observable
final class EpisodeNames {

    static let shared = EpisodeNames()

    /// By `Media.id`, and in every show by `Episode.id`
    private var names: [String: [String: String]]

    /// Kept, because the user's own files are watched without a connection as well. If the system needs
    /// the space, they are asked for again
    private static let file = URL.cachesDirectory.appending(path: "episode-names.json")

    private init() {
        let saved = try? JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: Self.file))
        names = saved ?? [:]
    }

    func name(of episode: Episode, in work: String) -> String? { names[work]?[episode.id] }

    /// Asks only about the seasons where something is still without a name
    func learn(_ episodes: [Episode], of show: Media) async {
        guard show.type == .show else { return }
        let nameless = Set(episodes.filter { name(of: $0, in: show.id) == nil }.compactMap(\.season))
        for season in nameless.sorted() {
            // nobody waits for the names, and the next opening tries again
            guard let found = try? await TMDBClient().episodeNames(ofSeason: season, of: show.sourceId), !found.isEmpty else { continue }
            for (number, name) in found { names[show.id, default: [:]][Episode(season: season, number: number).id] = name }
            try? JSONEncoder().encode(names).write(to: Self.file, options: .atomic)
        }
    }
}
