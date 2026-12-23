//
//  LibraryItem.swift
//  waywatch
//
//  A work saved in the user's library
//
import Foundation
import OSLog
import SwiftData

/// Every property has a default value or is optional: SwiftData needs it to migrate
/// an existing library on its own, and CloudKit to sync it
@Model
class LibraryItem {
    @Attribute(originalName: "tmdbId") var sourceId: Int = 0
    var type: MediaType = MediaType.movie
    var name: String = ""
    var creator: String? = nil
    var overview: String = ""
    /// public rating out of 10
    var rating: Double?
    var poster: URL?
    var year: Int?
    var genres: [String] = []
    var page: URL? = nil

    var addedAt: Date = Date.now
    var status: LibraryStatus = LibraryStatus.planned
    /// nil also for works completed before the app started to remember it
    var finishedAt: Date? = nil

    /// The user's marks in the order of `ScoreCard.criteria`; empty until rated
    var marks: [Int] = []

    /// Episodes or chapters behind the user
    var progress: Int = 0
    /// Episodes or chapters in the whole work; nil while it is unknown or still coming out
    var unitCount: Int? = nil
    /// Length of one episode, or of the whole movie or album
    var unitMinutes: Int? = nil

    /// The same work on the site it is read from, see `Reading`
    var readingSlug: String? = nil
    /// Ids of the chapters on that site
    var readChapters: [Int] = []
    /// Where the reader was closed: the chapter and the part of it behind, from 0 to 1
    var openChapter: Int? = nil
    var openPosition: Double = 0

    @Relationship(deleteRule: .cascade, inverse: \Session.item) var sessions: [Session]? = []

    init(from media: Media) {
        self.sourceId = media.sourceId
        self.type = media.type
        self.name = media.name
        self.creator = media.creator
        self.overview = media.overview
        self.rating = media.rating
        self.poster = media.poster
        self.year = media.year
        self.genres = media.genres
        self.page = media.page
    }

    var media: Media {
        Media(sourceId: sourceId, type: type, name: name, creator: creator, poster: poster,
              overview: overview, year: year, rating: rating, genres: genres, page: page)
    }

    /// The user's score out of 100
    var score: Double? { ScoreCard.total(of: marks) }

    var secondsSpent: Int { (sessions ?? []).reduce(0) { $0 + $1.seconds } }

    /// Keeps the date of finishing and the progress in step with the status
    func move(to newStatus: LibraryStatus, on date: Date = .now) {
        if newStatus == .completed {
            if status != .completed { finishedAt = date }
            if let unitCount { progress = max(progress, unitCount) }
        } else {
            finishedAt = nil
        }
        status = newStatus
    }
}

// MARK: - Library operations

extension ModelContext {

    func libraryItem(for media: Media) -> LibraryItem? {
        let sourceId = media.sourceId
        let sameId = try? fetch(FetchDescriptor<LibraryItem>(predicate: #Predicate { $0.sourceId == sourceId }))
        return sameId?.first { $0.type == media.type }
    }

    /// Adds the work to the library if it isn't there yet
    func setStatus(_ status: LibraryStatus, of media: Media) {
        if let item = libraryItem(for: media) {
            item.move(to: status)
        } else {
            let item = LibraryItem(from: media)
            item.move(to: status)
            insert(item)
        }
        saveNow()
    }

    /// A score means the work is finished, unless the user has said otherwise
    func setMarks(_ marks: [Int], of media: Media) {
        if let item = libraryItem(for: media) {
            item.marks = marks
            if item.status == .planned { item.move(to: .completed) }
        } else {
            let item = LibraryItem(from: media)
            item.move(to: .completed)
            item.marks = marks
            insert(item)
        }
        saveNow()
    }

    /// Writes a sitting down. A plan becomes a started work, and the last episode finishes it
    func log(_ session: Session, for item: LibraryItem, finishes: Bool = false) {
        insert(session)
        session.item = item
        item.progress += session.units
        if let unitCount = item.unitCount { item.progress = min(item.progress, unitCount) }

        let isLastUnit = session.units > 0 && item.progress == item.unitCount
        if finishes || isLastUnit {
            item.move(to: .completed, on: session.date)
        } else if item.status == .planned || item.status == .onHold {
            item.move(to: .progress)
        }
        saveNow()
    }

    func deleteSession(_ session: Session) {
        if let item = session.item { item.progress = max(0, item.progress - session.units) }
        delete(session)
        saveNow()
    }

    func setProgress(_ progress: Int, of item: LibraryItem) {
        item.progress = max(0, progress)
        saveNow()
    }

    func setLength(_ length: MediaLength, of item: LibraryItem) {
        // a source that doesn't know the length must not erase what is already known
        item.unitCount = length.units ?? item.unitCount
        item.unitMinutes = length.minutes ?? item.unitMinutes
        saveNow()
    }

    func removeFromLibrary(_ media: Media) {
        if let item = libraryItem(for: media) {
            if let slug = item.readingSlug { ReadingStore.deleteEverything(of: slug) }
            delete(item)
        }
        saveNow()
    }

    /// Older versions let the user save `notAdded` on an item that is in the library
    func repairStatuses() {
        guard let items = try? fetch(FetchDescriptor<LibraryItem>()) else { return }
        for item in items where item.status == .notAdded {
            item.status = .planned
        }
        saveNow()
    }

    /// Autosave comes with a delay, and a change made just before the app is stopped
    /// from Xcode or crashes would be lost
    func saveNow() {
        guard hasChanges else { return }
        do {
            try save()
        } catch {
            // the change stays in memory, so autosave will try again
            Logger(subsystem: "waywatch", category: "library").error("Couldn't save: \(error)")
        }
    }
}

extension [LibraryItem] {
    /// Lookup by `Media.id`, for screens that show works from the sources
    var byMediaId: [String: LibraryItem] {
        Dictionary(map { ($0.media.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
