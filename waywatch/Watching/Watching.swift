//
//  Watching.swift
//  waywatch
//
//  Watching anime inside the app. Like in Reading, everything that depends on a site lives
//  in this folder, and the switch below turns all of it off: with it on, the app is for
//  personal use only
//
import Foundation

enum Watching {
    static let isEnabled = true

    static func isAvailable(for type: MediaType) -> Bool { isEnabled && type == .anime }

    /// AniList and AniLibria both know the number of a work on MyAnimeList, so a match by it
    /// is certain. nil when the site has nothing with this number
    static func findRelease(for item: LibraryItem) async throws -> Release? {
        let names = try await AniListClient().names(of: item.sourceId)
        guard let malId = names.malId else { return nil }
        for name in names.titles {
            if let release = try await AniLibriaClient.shared.search(name).first(where: { $0.malId == malId }) { return release }
        }
        return nil
    }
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
    let opening: Span?
    let ending: Span?
    /// by the height of the picture
    let streams: [Int: URL]

    var title: String { "Episode \(number.formatted(.number.locale(.interface)))" }

    /// The wanted quality, or the closest one below it; old series have no 1080p
    func stream(for quality: VideoQuality) -> URL? {
        let heights = streams.keys.sorted()
        return (heights.last { $0 <= quality.rawValue } ?? heights.first).flatMap { streams[$0] }
    }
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
