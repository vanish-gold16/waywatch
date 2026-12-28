//
//  LibSocial.swift
//  waywatch
//
//  MangaLib and AnimeLib belong to one family of sites and share one API. It has no
//  documentation, so the fields come from its real answers
//
import Foundation

struct LibSocial: Hashable {

    static let mangaLib = LibSocial(siteId: 1)
    static let animeLib = LibSocial(siteId: 5)

    static let guest = Guest()
    /// One for both sites, because behind them is one server
    private static var turn = Turn(every: .seconds(1))
    private static let api = URL(string: "https://api.lib.social/api/")!

    let siteId: Int

    func load<Answer: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> Answer {
        let whole: Envelope<Answer> = try await answer(path, query: query)
        return whole.data
    }

    /// A part of a long list, and whether something is left after it. Nothing of it stays on the disk
    func loadPart<Answer: Decodable>(_ path: String, query: [URLQueryItem]) async throws -> (Answer, hasMore: Bool) {
        let part: PartEnvelope<Answer> = try await answer(path, query: query, isKept: false)
        return (part.data, part.meta.hasNextPage)
    }

    private func answer<Whole: Decodable>(_ path: String, query: [URLQueryItem], isKept: Bool = true) async throws -> Whole {
        var url = Self.api.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(String(siteId), forHTTPHeaderField: "Site-Id")
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        let data = try await Self.guest.send(request, isKept: isKept)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Whole.self, from: data)
    }

    /// Every answer is wrapped into "data"
    private struct Envelope<Content: Decodable>: Decodable { let data: Content }

    private struct PartEnvelope<Content: Decodable>: Decodable {
        let data: Content
        let meta: Meta
    }
    private struct Meta: Decodable { let hasNextPage: Bool }
}
