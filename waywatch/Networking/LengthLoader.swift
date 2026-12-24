//
//  LengthLoader.swift
//  waywatch
//
//  A work marked as watched counts in the statistics only when its length is known, and the
//  detail screen may never be opened. So the missing lengths are asked for here, one by one
//
import Foundation
import SwiftData

enum LengthLoader {

    private static var isRunning = false
    /// failed since the app was opened; the next opening tries again
    private static var failed: Set<PersistentIdentifier> = []

    static func fill(_ context: ModelContext) {
        guard !isRunning else { return }
        isRunning = true
        Task {
            // looked up anew every time: works come and go meanwhile
            while let item = next(in: context) {
                let id = item.persistentModelID
                do {
                    let length = try await Catalog.length(of: item.media)
                    // meanwhile a file could have brought its own number of pages
                    if !item.isDeleted, item.modelContext != nil, item.needsLength { context.setLength(length, of: item) }
                } catch {
                    failed.insert(id)
                    // the rest would get the same answer
                    if case SourceError.badStatus(429) = error { break }
                    if error is GuestError { break }
                }
                try? await Task.sleep(for: item.type.pause)
            }
            isRunning = false
        }
    }

    private static func next(in context: ModelContext) -> LibraryItem? {
        let items = (try? context.fetch(FetchDescriptor<LibraryItem>())) ?? []
        return items.first { item in
            (item.status == .completed || item.progress > 0) && item.needsLength && !failed.contains(item.persistentModelID)
        }
    }
}

private extension MediaType {
    /// AniList allows 30 requests a minute, Apple about 20 and Comic Vine 200 an hour.
    /// The sources of books keep their own time
    var pause: Duration {
        switch self {
        case .movie, .show, .game, .book: .milliseconds(300)
        case .anime, .manga: .seconds(2.2)
        case .album, .comic: .seconds(3.2)
        }
    }
}
