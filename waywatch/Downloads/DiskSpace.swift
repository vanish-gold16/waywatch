//
//  DiskSpace.swift
//  waywatch
//
//  How much of the phone the downloads take
//
import Foundation

nonisolated enum DiskSpace {

    /// Bytes with everything inside. A season is thousands of small files, so not on the main thread
    @concurrent
    static func size(of places: [URL]) async -> Int {
        places.reduce(0) { total, place in
            let inside = FileManager.default.enumerator(at: place, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
            // a video is a file itself, with nothing inside
            let files = [place] + (inside?.allObjects ?? []).compactMap { $0 as? URL }
            return total + files.reduce(0) { sum, file in
                sum + ((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
            }
        }
    }
}

extension LibraryItem {

    /// Folders and videos of the downloaded chapters and episodes; empty when there are none
    var downloads: [URL] {
        var places: [URL] = []
        if let slug = readingSlug, !ReadingStore.savedChapters(of: slug).isEmpty { places.append(ReadingStore.folder(of: slug)) }
        if let release = releaseId { places += WatchingStore.videos(of: release) }
        return places
    }
}
