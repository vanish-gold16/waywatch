//
//  Merge.swift
//  waywatch
//
//  One work is one record. When a file has got a record of its own next to the one from the catalog, the two
//  become one here, with everything the user has done with either
//
import Foundation
import Observation
import SwiftData

struct Merge: Hashable, Identifiable {

    nonisolated enum Side { case leaving, staying }

    /// What the user has to say, because only one of the two can stay. nil while there is nothing to choose from,
    /// or nobody has chosen yet
    struct Choice {
        var score: Side?
        var finish: Side?
        var files: Side?
    }

    /// The record that goes away
    let leaving: LibraryItem
    /// The one that goes on, with the name and the poster of the catalog
    let staying: LibraryItem

    var id: PersistentIdentifier { leaving.persistentModelID }

    init(leaving: LibraryItem, staying: LibraryItem) {
        self.leaving = leaving
        self.staying = staying
    }

    /// The one from the catalog stays, and of two alike the first
    init(_ one: LibraryItem, with other: LibraryItem) {
        self = one.media.isOwn && !other.media.isOwn ? Merge(leaving: one, staying: other) : Merge(leaving: other, staying: one)
    }

    func item(on side: Side) -> LibraryItem { side == .leaving ? leaving : staying }

    // MARK: - What can't be had both ways

    var hasTwoScores: Bool {
        leaving.score != nil && staying.score != nil && leaving.marks != staying.marks
    }

    /// Another day, not another minute. A day that nobody remembers gives way without a question
    var hasTwoFinishes: Bool {
        guard leaving.status == .completed, staying.status == .completed,
              let one = leaving.finishedAt, let other = staying.finishedAt else { return false }
        return !Calendar.current.isDate(one, inSameDayAs: other)
    }

    /// Places in the record that stays where both have a file
    var crowdedPlaces: [VideoPlace] {
        guard leaving.type.hasVideos else { return [] }
        return leaving.ownPlaces(in: staying.media).map(\.to).filter { VideoStore.shared.file(of: $0) != nil }
    }

    var hasTwoFiles: Bool {
        leaving.type == .book ? leaving.bookURL != nil && staying.bookURL != nil : !crowdedPlaces.isEmpty
    }

    /// A file on its way would come to a record that isn't there any more
    var isWaiting: Bool { [leaving, staying].contains { !VideoImports.shared.jobs(of: $0.media.id).isEmpty } }

    var needsChoice: Bool { hasTwoScores || hasTwoFinishes || hasTwoFiles }

    func isSettled(by choice: Choice) -> Bool {
        (!hasTwoScores || choice.score != nil) && (!hasTwoFinishes || choice.finish != nil) && (!hasTwoFiles || choice.files != nil)
    }
}

// MARK: - Finding pairs

extension Media {

    /// Whether the two are likely one work. Only the names tell, so the user has the last word
    func resembles(_ other: Media) -> Bool {
        // a catalog knows its own works apart: two of the same name are two works there
        guard id != other.id, isOwn || other.isOwn || sourceName != other.sourceName else { return false }
        // a movie of Japanese animation is an anime in the catalog
        let isFilm = type == .anime && other.isOwnMovie || isOwnMovie && other.type == .anime
        return (type == other.type || isFilm) && isCalled(like: other) && !DifferentWorks.shared.contains(self, other)
    }

    /// The year of a book is that of any edition, and there the author tells more
    func isCalled(like other: Media) -> Bool {
        guard type == .book else {
            // a year apart: a movie can come to a festival first
            return name.words == other.name.words && abs((year ?? other.year ?? 0) - (other.year ?? year ?? 0)) <= 1
        }
        let title = name.words, otherTitle = other.name.words
        if title != otherTitle {
            // only one of them has a subtitle, or they are two parts of a series
            guard title == other.name.shortWords || otherTitle == name.shortWords else { return false }
            return hasCommonAuthor(with: other) == true
        }
        return hasCommonAuthor(with: other) ?? true
    }

    /// "Булгаков М. А." and "Михаил Булгаков". nil when nobody knows who wrote one of them
    func hasCommonAuthor(with other: Media) -> Bool? {
        let authors = [Set((creator ?? "").words), Set((other.creator ?? "").words)]
        return authors.contains([]) ? nil : !authors[0].isDisjoint(with: authors[1])
    }
}

extension [LibraryItem] {

    /// Every work that is here twice
    var pairs: [Merge] {
        // two of one catalog are never a pair, and most libraries have nothing else
        var suspects = filter { $0.type == .book || $0.type == .movie || $0.type == .anime }
        guard suspects.contains(where: { $0.type == .book || $0.media.isOwn }) else { return [] }
        // of three, the one from the catalog is the first to get its other half
        suspects = suspects.filter { !$0.media.isOwn } + suspects.filter(\.media.isOwn)
        let groups = Dictionary(grouping: suspects) { $0.name.shortWords }
        var paired: Set<PersistentIdentifier> = []
        return suspects.compactMap { item in
            guard let group = groups[item.name.shortWords], group.count > 1, !paired.contains(item.persistentModelID),
                  let other = group.first(where: { !paired.contains($0.persistentModelID) && $0.media.resembles(item.media) })
            else { return nil }
            paired.formUnion([item.persistentModelID, other.persistentModelID])
            let pair = Merge(item, with: other)
            return pair.isWaiting ? nil : pair
        }
    }
}

nonisolated extension String {
    /// Without a subtitle or the name of a series: "The Plague (Vintage International)"
    var shortTitle: String {
        prefix { !":([".contains($0) }.trimmingCharacters(in: .whitespaces).nonEmpty ?? self
    }

    var shortWords: [String] { shortTitle.words }
}

/// Works of one name that the user has told apart, so nobody asks about them again
@Observable
final class DifferentWorks {

    static let shared = DifferentWorks()
    private static let key = "differentWorks"

    private var pairs = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])

    private func name(of one: Media, _ other: Media) -> String { [one.id, other.id].sorted().joined(separator: " ") }

    func contains(_ one: Media, _ other: Media) -> Bool { pairs.contains(name(of: one, other)) }

    func add(_ one: Media, _ other: Media) {
        pairs.insert(name(of: one, other))
        UserDefaults.standard.set(pairs.sorted(), forKey: Self.key)
    }
}

// MARK: - Merging

extension ModelContext {

    /// The user has found out what work it is. Its record turns into the one of the catalog, or joins it when the
    /// library has it already. Either way one record is left, and the files are with it
    func link(_ item: LibraryItem, to media: Media, choice: Merge.Choice = Merge.Choice()) throws {
        guard item.media.id != media.id else { return }
        if let known = libraryItem(for: media) { return try merge(Merge(leaving: item, staying: known), choice: choice) }
        let old = item.media
        item.turnIntoEpisode(of: media)
        try moveFiles(of: item, to: media)
        item.become(media)
        if old.isOwn { Successors.shared.add(media, after: old) }
        saveNow()
    }

    func merge(_ pair: Merge, choice: Merge.Choice = Merge.Choice()) throws {
        let leaving = pair.leaving, staying = pair.staying
        let old = leaving.media
        let crowded = pair.hasTwoFiles && choice.files != .leaving ? pair.crowdedPlaces : []
        let bringsFile = leaving.type == .book && leaving.bookURL != nil && (staying.bookURL == nil || choice.files == .leaving)
        leaving.turnIntoEpisode(of: staying.media)
        try moveFiles(of: leaving, to: staying.media, except: crowded, bringsBook: bringsFile)
        staying.absorb(leaving, choice: choice, bringsBook: bringsFile)
        if old.isOwn { Successors.shared.add(staying.media, after: old) }
        // Written down before the record goes away, which takes a second. The files have moved already
        saveNow()
        removeFromLibrary(old)
    }

    /// Only the files and the place in them, for a work that got them by mistake but was watched or read elsewhere
    func giveFiles(of item: LibraryItem, to media: Media) throws {
        if libraryItem(for: media) == nil { setStatus(.planned, of: media) }
        guard let other = libraryItem(for: media) else { return }
        try moveFiles(of: item, to: media)
        if item.type == .book { other.takeBookPlace(from: item) } else { other.takePlace(from: item) }
        saveNow()
    }

    private func moveFiles(of item: LibraryItem, to media: Media, except crowded: [VideoPlace] = [], bringsBook: Bool = true) throws {
        if item.type == .book {
            if bringsBook { try BookStore.shared.move(from: item.sourceId, to: media.sourceId) }
        } else if item.type.hasVideos {
            let moves = item.ownPlaces(in: media).filter { !crowded.contains($0.to) }
            // what was on its way there would take the place again
            let places = Set(moves.map(\.to))
            VideoImports.shared.cancel { places.contains($0) }
            try VideoStore.shared.move(moves)
        }
    }
}

private extension LibraryItem {

    /// The same work under its name in the catalog
    func become(_ media: Media) {
        let old = self.media
        if !old.isOwn {
            // the length and the sites belong to the work it was taken for
            forgetSites()
            // the pages of a book are counted in the file, which is still the same
            if type != .book { unitCount = nil }
            releasedCount = nil
            unitMinutes = nil
            seasonCounts = []
        }
        sourceId = media.sourceId
        type = media.type
        name = media.name
        creator = media.creator
        overview = media.overview
        rating = media.rating
        poster = media.poster?.isFileURL == true ? nil : media.poster
        year = media.year
        genres = media.genres
        page = media.page
        lengthCheckedAt = nil
    }

    /// A movie of Japanese animation: the catalog of anime has it as a work of one episode. Before the file moves,
    /// its name says which one
    func turnIntoEpisode(of media: Media) {
        guard type == .movie, media.type == .anime else { return }
        let episode = videoURL.map(Self.episode) ?? Episode(season: nil, number: 1)
        if openSecond > 0 { openEpisode = episode.id }
        for note in notes ?? [] {
            note.partTitle = episode.title
            note.partOrder = episode.number
            note.partId = episode.id
        }
        guard status == .completed else { return }
        progress = Int(episode.number)
        // one episode out of many doesn't finish the work
        if episode.number > 1 { move(to: .progress, on: finishedAt ?? .now) }
    }

    private func forgetSites() {
        if let link = readingLink { modelContext?.forgetFiles(of: link) }
        readingSlug = nil
        readChapters = []
        openChapter = nil
        for site in WatchingSite.allCases {
            if let release = release(on: site) { modelContext?.forgetFiles(of: release) }
        }
        releaseId = nil
        animeLibId = nil
        watchingSite = nil
    }

    /// Whatever the user has done with the other record goes on here
    func absorb(_ other: LibraryItem, choice: Merge.Choice, bringsBook: Bool) {
        for session in other.sessions ?? [] { session.item = self }
        for note in other.notes ?? [] { note.item = self }
        if choice.score == .leaving || score == nil { (marks, rankOrder) = (other.marks, other.rankOrder) }
        // the place by hand is one among the works with this number
        if rankOrder == nil, shownScore == other.shownScore { rankOrder = other.rankOrder }

        let days = [finishedAt, other.finishedAt]
        if status == .completed, other.status == .completed {
            finishedAt = choice.finish == .leaving ? days[1] ?? days[0] : days[0] ?? days[1]
        } else {
            finishedAt = days[0] ?? days[1]
        }
        startedAt = [startedAt, other.startedAt].compactMap(\.self).min()
        resumedAt = [resumedAt, other.resumedAt].compactMap(\.self).max()
        if status.weight < other.status.weight { status = other.status }
        if status != .completed { finishedAt = nil }
        // one of them was finished before the other was started
        if let start = startedAt, let end = finishedAt, start > end { startedAt = nil }
        addedAt = min(addedAt, other.addedAt)

        if type == .book {
            takePages(from: other, withFile: bringsBook)
        } else {
            unitCount = unitCount ?? other.unitCount
            releasedCount = releasedCount ?? other.releasedCount
            if seasonCounts.isEmpty { seasonCounts = other.seasonCounts }
            progress = max(progress, other.progress, status == .completed ? unitCount ?? releasedCount ?? 0 : 0)
        }
        unitMinutes = unitMinutes ?? other.unitMinutes
        takeSites(from: other)
        if choice.files != .staying { takePlace(from: other) }
    }

    /// With the marks and the downloads, which stay where they are: their folders are called like the title on the site
    private func takeSites(from other: LibraryItem) {
        if readingSlug == nil || readingSlug == other.readingSlug {
            readChapters += other.readChapters.filter { !readChapters.contains($0) }
            if openChapter == nil, let chapter = other.openChapter {
                openChapter = chapter
                openPosition = other.openPosition
            }
            readingSlug = other.readingSlug ?? readingSlug
            other.readingSlug = nil
        }
        let site = watchingSite ?? other.watchingSite
        if releaseId == nil || releaseId == other.releaseId {
            releaseId = other.releaseId ?? releaseId
            other.releaseId = nil
        }
        if animeLibId == nil || animeLibId == other.animeLibId {
            animeLibId = other.animeLibId ?? animeLibId
            other.animeLibId = nil
        }
        watchingSite = site
        translation = translation ?? other.translation
    }
}
