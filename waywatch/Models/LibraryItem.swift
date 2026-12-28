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
    /// The days between these two are what the statistics are counted by. nil when nobody
    /// remembers, or for works that got here before the app started to ask
    var startedAt: Date? = nil
    var finishedAt: Date? = nil
    /// When the user last went on with the work without a sitting: put it in progress, typed the progress in,
    /// or marked a chapter or an episode
    var resumedAt: Date? = nil

    /// The user's marks in the order of `ScoreCard.criteria`; empty until rated
    var marks: [Int] = []
    /// The place among the works with the same score, once the user has put them in order, see `Ranking`
    var rankOrder: Int? = nil

    /// Episodes, chapters or issues behind the user
    var progress: Int = 0
    /// The same in the whole work; nil while it is unknown or still coming out
    var unitCount: Int? = nil
    /// The same while the work is still coming out: how many there are so far
    var releasedCount: Int? = nil
    /// Length of one episode, or of the whole movie or album
    var unitMinutes: Int? = nil
    /// Episodes in every season of a show, from the first one: `progress` counts them all in a row
    var seasonCounts: [Int] = []
    /// When the source was last asked about the length
    var lengthCheckedAt: Date? = nil

    /// The same work on the site it is read from, see `Reading`
    var readingSlug: String? = nil
    /// Ids of the chapters or issues on that site
    var readChapters: [Int] = []
    /// Where the reader was closed: the chapter and the part of it behind, from 0 to 1.
    /// A book has no chapter here, and the part is that of the whole book
    var openChapter: Int? = nil
    var openPosition: Double = 0

    /// The exact place in the user's own file, in the words of Readium. The file itself is on the disk, see `BookStore`
    var bookPlace: String? = nil

    /// The same work on the sites it is watched on, see `Watching`. The first one is AniLibria
    var releaseId: Int? = nil
    var animeLibId: Int? = nil
    /// Where the episodes come from now
    var watchingSite: WatchingSite? = nil
    /// The team whose translation was picked last
    var translation: String? = nil
    /// Where the player was closed: the episode and the second in it
    var openEpisode: String? = nil
    var openSecond: Double = 0
    /// The sound picked in the user's own file, when there are several
    var soundTrack: String? = nil

    @Relationship(deleteRule: .cascade, inverse: \Session.item) var sessions: [Session]? = []
    @Relationship(deleteRule: .cascade, inverse: \Note.item) var notes: [Note]? = []

    init(from media: Media) {
        self.sourceId = media.sourceId
        self.type = media.type
        self.name = media.name
        self.creator = media.creator
        self.overview = media.overview
        self.rating = media.rating
        // the way to the cover from a file changes with every update of the app, so it is made anew in `media`
        self.poster = media.poster?.isFileURL == true ? nil : media.poster
        self.year = media.year
        self.genres = media.genres
        self.page = media.page
    }

    var media: Media {
        Media(sourceId: sourceId, type: type, name: name, creator: creator,
              poster: poster ?? ownCover,
              overview: overview, year: year, rating: rating, genres: genres, page: page)
    }

    /// Out of the user's own file, for a work that no catalog has a picture of
    private var ownCover: URL? {
        switch type {
        case .book: BookStore.cover(of: sourceId)
        case .movie, .show, .anime: VideoStore.shared.cover(of: Media(sourceId: sourceId, type: type, name: name).id)
        case .manga, .comic, .game, .album: nil
        }
    }

    /// The user's score out of 100
    var score: Double? { ScoreCard.total(of: marks) }

    /// The number on the screen. The formatter takes a half to the even side, so 72.5 is shown as 72
    var shownScore: Int? { score.map { Int($0.rounded(.toNearestOrEven)) } }

    /// Keeps the dates and the progress in step with the status
    func move(to newStatus: LibraryStatus, on date: Date = .now) {
        if newStatus == .completed {
            if status != .completed { finishedAt = date }
            if let count = unitCount ?? (status == .completed ? nil : releasedCount) { progress = max(progress, count) }
        } else {
            finishedAt = nil
        }
        if newStatus == .progress, startedAt == nil { startedAt = date }
        if newStatus == .progress, status != .progress { resume(on: date) }
        if newStatus == .planned {
            startedAt = nil
            resumedAt = nil
        }
        let isFinishing = newStatus == .completed && status != .completed
        status = newStatus
        if isFinishing {
            moveBookmark()
            rewind()
        }
    }

    /// An evening from the past doesn't hide what was done after it
    func resume(on date: Date = .now) {
        resumedAt = max(resumedAt ?? date, date)
    }
}

// MARK: - Library operations

/// Saves a removed record once it has left the screen, see `saveOnceGone`
private var removal: Task<Void, Never>?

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

    /// A finished work with the day it was finished on, nil when nobody remembers
    func complete(_ media: Media, on date: Date?) {
        setStatus(.completed, of: media)
        guard let item = libraryItem(for: media) else { return }
        item.finishedAt = date
        if let date, let startedAt = item.startedAt, startedAt > date { item.startedAt = nil }
        saveNow()
    }

    /// A score means the work is finished, unless the user has said otherwise
    func setMarks(_ marks: [Int], of media: Media) {
        if let item = libraryItem(for: media) {
            let oldScore = item.shownScore
            item.marks = marks
            // that place was among the works with the old score
            if item.shownScore != oldScore { item.rankOrder = nil }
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
        session.isRepeat = item.isRepeat(on: session.date)
        session.item = item
        item.progress += session.units
        if let unitCount = item.unitCount { item.progress = min(item.progress, unitCount) }

        let isLastUnit = session.units > 0 && item.progress == item.unitCount
        if finishes || isLastUnit {
            item.move(to: .completed, on: session.date)
        } else if item.status == .planned || item.status == .onHold {
            item.move(to: .progress, on: session.date)
        }
        // an evening from the past can turn out to be the first one
        if let startedAt = item.startedAt { item.startedAt = min(startedAt, session.date) }
        if session.units > 0 { item.moveBookmark() }
        saveNow()
    }

    /// Writes the sitting down, or brings the one already written up to date.
    /// Unlike `log`, leaves the progress alone: the reader or the player has already moved it
    func saveSitting(_ session: Session?, seconds: Int, units: Int, of item: LibraryItem) -> Session? {
        // something opened by mistake is not a sitting
        guard seconds >= 20 || units > 0 else { return session }
        if let session {
            session.seconds = seconds
            session.units = units
            // a new season of a show that was finished
            if units > 0 { session.isRepeat = false }
            saveNow()
            return session
        }
        let session = Session(date: .now.addingTimeInterval(TimeInterval(-seconds)), seconds: seconds, units: units)
        insert(session)
        // the last chapter or episode finishes the work before this evening is written down
        session.isRepeat = units == 0 && item.isRepeat(on: session.date)
        session.item = item
        if item.status == .planned || item.status == .onHold { item.move(to: .progress) }
        saveNow()
        return session
    }

    func deleteSession(_ session: Session) {
        if let item = session.item { item.progress = max(0, item.progress - session.units) }
        delete(session)
        saveNow()
    }

    func setProgress(_ progress: Int, of item: LibraryItem) {
        // the field writes the same number again when it is only looked at
        guard item.progress != max(0, progress) else { return }
        item.progress = max(0, progress)
        item.resume()
        item.moveBookmark()
        saveNow()
    }

    func setLength(_ length: MediaLength, of item: LibraryItem) {
        // a source that doesn't know the length must not erase what is already known
        item.unitCount = length.units ?? item.unitCount
        item.unitMinutes = length.minutes ?? item.unitMinutes
        if !length.seasons.isEmpty { item.seasonCounts = length.seasons }
        // the whole number without this one means that everything is out
        item.releasedCount = length.units == nil ? length.released ?? item.releasedCount : length.released
        item.lengthCheckedAt = .now
        // finished before the length was known
        if item.status == .completed, item.progress == 0 { item.progress = item.unitCount ?? item.releasedCount ?? 0 }
        saveNow()
    }

    func removeFromLibrary(_ media: Media) {
        if let item = libraryItem(for: media) {
            if let link = item.readingLink { forgetFiles(of: link) }
            for site in WatchingSite.allCases {
                if let release = item.release(on: site) { forgetFiles(of: release) }
            }
            if item.type == .book { BookStore.shared.deleteEverything(of: item.sourceId) }
            if item.type.hasVideos {
                VideoImports.shared.cancel(media.id)
                VideoStore.shared.deleteEverything(of: media.id)
            }
            delete(item)
        }
        saveOnceGone()
    }

    /// The lists leave a deleted record out at once, but a row or a section that is still going away
    /// may read it again. After saving there is nothing to read, and that stops the app
    func saveOnceGone() {
        removal?.cancel()
        removal = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            removal = nil
            saveNow()
        }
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
        // any save would take the removed record away too early
        guard hasChanges, removal == nil else { return }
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
