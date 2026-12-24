//
//  DiskSpace.swift
//  waywatch
//
//  How much of the phone the downloads and the user's own files take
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
        if let link = readingLink, !ReadingStore.savedChapters(of: link).isEmpty { places.append(ReadingStore.folder(of: link)) }
        if let release = releaseId { places += WatchingStore.videos(of: release) }
        return places
    }

    /// Everything that takes the space. The user's own book is not one of the `downloads`: those can come again,
    /// so they may go away without a question, and all at once
    var files: [URL] { downloads + [bookURL].compactMap(\.self) }
}
