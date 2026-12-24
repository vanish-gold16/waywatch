//
//  WatchingStore.swift
//  waywatch
//
//  Files of the player: the list of episodes of every linked title
//
import Foundation

enum WatchingStore {

    /// Not in Caches: the system empties those when it runs out of space
    private static let root = URL.applicationSupportDirectory.appending(path: "Watching")

    private static func listFile(of release: Int) -> URL { root.appending(path: "\(release).json") }

    /// Kept, so that the list opens without a connection
    static func episodes(of release: Int) -> [Episode]? {
        guard let data = try? Data(contentsOf: listFile(of: release)) else { return nil }
        return try? JSONDecoder().decode([Episode].self, from: data)
    }

    static func save(_ episodes: [Episode], of release: Int) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(episodes).write(to: listFile(of: release), options: .atomic)
    }

    /// A new episode comes out once a week, so an hour is fresh enough
    static func isFresh(_ release: Int) -> Bool {
        let date = try? listFile(of: release).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return date.map { $0.distance(to: .now) < 3600 } ?? false
    }

    static func deleteEverything(of release: Int) {
        try? FileManager.default.removeItem(at: listFile(of: release))
    }
}
