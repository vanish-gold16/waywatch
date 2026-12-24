//
//  WatchingStore.swift
//  waywatch
//
//  Files of the player. One folder per title: the list of episodes and the downloaded ones
//
import Foundation

enum WatchingStore {

    /// Not in Caches: the system empties those when it runs out of space
    private static let root = URL.applicationSupportDirectory.appending(path: "Watching")

    private static func folder(of release: Int) -> URL { root.appending(path: String(release)) }

    /// Only the first site gives videos, and its folders are plain numbers
    private static func folder(of release: ReleaseLink) -> URL {
        switch release.site {
        case .aniLibria: folder(of: release.id)
        case .animeLib: root.appending(path: "animelib-\(release.id)")
        }
    }

    private static func makeFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // everything here can be downloaded again, so it has no place in a backup
        var root = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
    }

    /// Unlinked or removed from the library
    static func deleteEverything(of release: ReleaseLink) {
        try? FileManager.default.removeItem(at: folder(of: release))
    }

    // MARK: - List of episodes

    private static func listFile(of release: ReleaseLink) -> URL { folder(of: release).appending(path: "episodes.json") }

    /// Kept, so that the list opens without a connection
    static func episodes(of release: ReleaseLink) -> [Episode]? {
        guard let data = try? Data(contentsOf: listFile(of: release)) else { return nil }
        return try? JSONDecoder().decode([Episode].self, from: data)
    }

    static func save(_ episodes: [Episode], of release: ReleaseLink) throws {
        try makeFolder(folder(of: release))
        try JSONEncoder().encode(episodes).write(to: listFile(of: release), options: .atomic)
    }

    /// A new episode comes out once a week, so an hour is fresh enough
    static func isFresh(_ release: ReleaseLink) -> Bool {
        let date = try? listFile(of: release).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return date.map { $0.distance(to: .now) < 3600 } ?? false
    }

    // MARK: - Videos

    static func video(of episode: Episode, of release: Int) -> URL {
        folder(of: release).appending(path: "\(episode.id).mp4")
    }

    static func videos(of release: Int) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: folder(of: release), includingPropertiesForKeys: nil)
        return (files ?? []).filter { $0.pathExtension == "mp4" }
    }

    static func savedEpisodes(of release: Int) -> Set<String> {
        Set(videos(of: release).map { $0.deletingPathExtension().lastPathComponent })
    }

    static func deleteVideo(of episode: Episode, of release: Int) {
        try? FileManager.default.removeItem(at: video(of: episode, of: release))
    }

    /// With the drafts; the list stays
    static func deleteVideos(of release: Int) {
        for video in videos(of: release) { try? FileManager.default.removeItem(at: video) }
        try? FileManager.default.removeItem(at: folder(of: release).appending(path: "drafts"))
    }

    // MARK: - Drafts

    private static func draftFolder(of episode: Episode, of release: Int) -> URL {
        folder(of: release).appending(path: "drafts/\(episode.id)")
    }

    /// Pieces of a video that is not whole yet. The name differs for every quality:
    /// pieces of two of them don't fit together
    static func makeDraft(of episode: Episode, of release: Int, name: String) throws -> URL {
        let draft = draftFolder(of: episode, of: release).appending(path: name)
        try makeFolder(draft)
        return draft
    }

    static func deleteDraft(of episode: Episode, of release: Int) {
        try? FileManager.default.removeItem(at: draftFolder(of: episode, of: release))
    }
}
