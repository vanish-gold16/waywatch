//
//  LibSocial.swift
//  waywatch
//
//  MangaLib and AnimeLib belong to one family of sites and share one API. It has no
//  documentation, so the fields come from its real answers
//
import Foundation

struct LibSocial {

    static let mangaLib = LibSocial(siteId: 1)
    static let animeLib = LibSocial(siteId: 5)

    static let guest = Guest(name: "waywatch/1.0 (personal reader)")
    /// One for both sites, because behind them is one server
    private static var turn = Turn(every: .seconds(1))
    private static let api = URL(string: "https://api.lib.social/api/")!

    let siteId: Int

    func load<Answer: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> Answer {
        var url = Self.api.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(String(siteId), forHTTPHeaderField: "Site-Id")
        try await Task.sleep(until: Self.turn.take(), clock: .continuous)
        let data = try await Self.guest.send(request)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Envelope<Answer>.self, from: data).data
    }

    /// Every answer is wrapped into "data"
    private struct Envelope<Content: Decodable>: Decodable { let data: Content }
}
