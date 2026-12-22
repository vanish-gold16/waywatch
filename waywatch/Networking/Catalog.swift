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
        case .game: RAWGClient()
        case .album: AppleMusicClient()
        }
    }

    static func search(_ query: String, type: MediaType) async throws -> [Media] {
        try await source(for: type).search(query, type: type)
    }

    static func overview(of media: Media) async throws -> String {
        try await source(for: media.type).overview(of: media)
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
}
