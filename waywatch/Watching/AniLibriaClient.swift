//
//  AniLibriaClient.swift
//  waywatch
//
//  AniLibria: search and episodes. Its API is open and needs no key
//
import Foundation

final class AniLibriaClient {

    static let shared = AniLibriaClient()

    /// The player introduces itself with it too
    static let userAgent = "waywatch/1.0 (personal player)"
    private static let site = URL(string: "https://anilibria.top")!

    private let guest = Guest(name: userAgent)
    private var turn = Turn(every: .seconds(1))

    func search(_ query: String) async throws -> [Release] {
        let releases: [ReleaseAnswer] = try await load("app/search/releases", query: [URLQueryItem(name: "query", value: query)])
        return releases.map { release in
            Release(
                id: release.id,
                name: release.name.english?.nonEmpty ?? release.name.main,
                localName: release.name.main,
                kind: release.type?.value,
                year: release.year,
                episodeCount: release.episodesTotal,
                malId: release.mal?.id,
                cover: release.poster?.optimized?.preview.flatMap { URL(string: $0, relativeTo: Self.site)?.absoluteURL }
            )
        }
    }

    func episodes(of release: Int) async throws -> [Episode] {
        let release: ReleaseAnswer = try await load("anime/releases/\(release)")
        // the site itself doesn't show it here, so neither does the app
        guard release.isBlockedByGeo != true, release.isBlockedByCopyrights != true else { throw WatchingError.blocked }
        return (release.episodes ?? []).sorted { $0.ordinal < $1.ordinal }.map { episode in
            let streams = [480: episode.hls480, 720: episode.hls720, 1080: episode.hls1080]
            return Episode(
                id: episode.id,
                number: episode.ordinal,
                name: episode.name?.nonEmpty,
                seconds: episode.duration.flatMap { $0 > 0 ? $0 : nil },
                opening: episode.opening?.span,
                ending: episode.ending?.span,
                streams: streams.compactMapValues { $0.flatMap { URL(string: $0) } }
            )
        }
    }

    private func load<Answer: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> Answer {
        var url = Self.site.appending(path: "api/v1/\(path)")
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // the list of episodes must be fresh, an old answer could miss today's one
        request.cachePolicy = .reloadRevalidatingCacheData
        try await Task.sleep(until: turn.take(), clock: .continuous)
        return try JSONDecoder().decode(Answer.self, from: try await guest.send(request))
    }
}

enum WatchingError: LocalizedError {
    case blocked
    case noVideo

    var errorDescription: String? {
        switch self {
        case .blocked: "AniLibria doesn't show this title in your region."
        case .noVideo: "The site has no video for this episode."
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Answers

private extension AniLibriaClient {

    /// Search gives everything but the episodes. `convertFromSnakeCase` can't read "hls_1080"
    /// back, so the names are written out
    struct ReleaseAnswer: Decodable {
        let id: Int
        let name: Name
        let year: Int?
        let type: Kind?
        let mal: Number?
        let poster: Poster?
        let episodesTotal: Int?
        let isBlockedByGeo: Bool?
        let isBlockedByCopyrights: Bool?
        let episodes: [EpisodeAnswer]?

        enum CodingKeys: String, CodingKey {
            case id, name, year, type, mal, poster, episodes
            case episodesTotal = "episodes_total"
            case isBlockedByGeo = "is_blocked_by_geo"
            case isBlockedByCopyrights = "is_blocked_by_copyrights"
        }

        struct Name: Decodable { let main: String; let english: String? }
        struct Kind: Decodable { let value: String? }
        struct Number: Decodable { let id: Int? }
        struct Poster: Decodable { let optimized: Sizes? }
        struct Sizes: Decodable { let preview: String? }
    }

    struct EpisodeAnswer: Decodable {
        let id: String
        let ordinal: Double
        let name: String?
        let duration: Double?
        let opening: Mark?
        let ending: Mark?
        let hls480: String?
        let hls720: String?
        let hls1080: String?

        enum CodingKeys: String, CodingKey {
            case id, ordinal, name, duration, opening, ending
            case hls480 = "hls_480"
            case hls720 = "hls_720"
            case hls1080 = "hls_1080"
        }
    }

    /// Both ends are null when nobody has marked them
    struct Mark: Decodable {
        let start: Double?
        let stop: Double?

        var span: Episode.Span? {
            guard let start, let stop, stop > start else { return nil }
            return Episode.Span(start: start, end: stop)
        }
    }
}
