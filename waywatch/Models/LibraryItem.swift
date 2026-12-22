//
//  LibraryItem.swift
//  waywatch
//
//  A work saved in the user's library
//
import Foundation
import OSLog
import SwiftData

/// Properties added after the first version have default values,
/// so that SwiftData can migrate an existing library on its own
@Model
class LibraryItem {
    @Attribute(originalName: "tmdbId") var sourceId: Int
    var type: MediaType
    var name: String
    var creator: String? = nil
    var overview: String
    /// public rating out of 10
    var rating: Double?
    var poster: URL?
    var year: Int?
    var genres: [String] = []
    var page: URL? = nil

    var addedAt: Date
    var status: LibraryStatus

    /// The user's marks in the order of `ScoreCard.criteria`; empty until rated
    var marks: [Int] = []

    init(from media: Media, status: LibraryStatus = .planned) {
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
        self.addedAt = .now
        self.status = status
    }

    var media: Media {
        Media(sourceId: sourceId, type: type, name: name, creator: creator, poster: poster,
              overview: overview, year: year, rating: rating, genres: genres, page: page)
    }

    /// The user's score out of 100
    var score: Double? { ScoreCard.total(of: marks) }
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
            item.status = status
        } else {
            insert(LibraryItem(from: media, status: status))
        }
        saveNow()
    }

    /// A score means the work is finished, unless the user has said otherwise
    func setMarks(_ marks: [Int], of media: Media) {
        if let item = libraryItem(for: media) {
            item.marks = marks
            if item.status == .planned { item.status = .completed }
        } else {
            let item = LibraryItem(from: media, status: .completed)
            item.marks = marks
            insert(item)
        }
        saveNow()
    }

    func removeFromLibrary(_ media: Media) {
        if let item = libraryItem(for: media) { delete(item) }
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
    private func saveNow() {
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
