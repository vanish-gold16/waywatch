//
//  LibraryItem+Books.swift
//  waywatch
//
//  What a file and the reader of books write into the library
//
import Foundation
import SwiftData

extension LibraryItem {

    /// nil without a file on this phone
    var bookURL: URL? { type == .book ? BookStore.shared.file(of: sourceId) : nil }

    /// The bookmark follows a progress set by hand: a number typed in, an evening with the paper book,
    /// a book marked as finished. The next reading of a finished one starts from the beginning
    func moveBookmark() {
        guard type == .book else { return }
        bookPlace = nil
        openPosition = status == .completed ? 0 : unitCount.map { min(Double(progress) / Double(max($0, 1)), 1) } ?? 0
    }

    /// Only the place in the file, which goes where the file goes
    func takeBookPlace(from other: LibraryItem) {
        unitCount = unitCount ?? other.unitCount
        (bookPlace, openPosition) = (other.bookPlace, other.openPosition)
        if openPosition > 0, status == .planned { move(to: .progress) }
        other.moveBookmark()
    }

    /// Pages of another record of the same book. The two can count them differently, so parts are compared
    func takePages(from other: LibraryItem, withFile: Bool) {
        let mine = partRead, theirs = other.partRead
        let known = max(progress, other.progress)
        let place = (other.bookPlace, other.openPosition)
        // the same rule as for a new file, see `attach`
        if withFile, bookURL?.pathExtension.lowercased() == "pdf" { unitCount = other.unitCount ?? unitCount }
        unitCount = unitCount ?? other.unitCount
        progress = unitCount.map { count in [mine, theirs].compactMap(\.self).max().map { Int(($0 * Double(count)).rounded()) } ?? min(known, count) } ?? known
        if status == .completed, let unitCount { progress = unitCount }
        guard withFile else { return }
        // read further somewhere else
        if let mine, mine > max(theirs ?? 0, place.1) { return moveBookmark() }
        (bookPlace, openPosition) = place
    }

    /// From 0 to 1, nil while nobody knows how long the book is
    private var partRead: Double? {
        unitCount.flatMap { $0 > 0 ? min(Double(progress) / Double($0), 1) : nil }
    }
}

extension ModelContext {

    /// Gives the book its file, in place of the one it had
    func attach(_ draft: BookDraft, to item: LibraryItem) throws {
        try BookStore.shared.keep(draft, of: item.sourceId)
        if let count = draft.pageCount, draft.isPDF || item.unitCount == nil {
            // the pages of this very file are counted from now on, and the user stays in the same place
            if let unitCount = item.unitCount, unitCount > 0 {
                item.progress = Int((Double(item.progress) / Double(unitCount) * Double(count)).rounded())
            }
            item.unitCount = count
            if item.status == .completed { item.progress = count }
        }
        item.moveBookmark()
        saveNow()
    }

    /// The file has turned out to be of this book. What isn't in the library yet gets there as a plan
    func give(_ draft: BookDraft, to media: Media) throws {
        if libraryItem(for: media) == nil { setStatus(.planned, of: media) }
        if let item = libraryItem(for: media) { try attach(draft, to: item) }
    }

    /// The progress and the journal stay
    func deleteBookFile(of item: LibraryItem) {
        BookStore.shared.deleteFile(of: item.sourceId)
        item.moveBookmark()
        saveNow()
    }

    /// What the reader has seen so far. A book opened by mistake leaves nothing but the bookmark
    func saveReading(_ progress: BookProgress, at bookmark: String?, seconds: Int, isRepeat: Bool, session: Session?, of item: LibraryItem) -> Session? {
        item.bookPlace = bookmark
        item.openPosition = progress.visible.lowerBound
        defer { saveNow() }
        guard seconds >= 20 || session != nil || progress.isFinished else { return session }
        if item.unitCount == nil { item.unitCount = progress.pageCount.nonZero }
        if !isRepeat {
            item.progress = progress.reached
            if progress.gained > 0, item.status == .dropped { item.move(to: .progress) }
        }
        if progress.isFinished {
            if item.status != .completed { item.move(to: .completed) }
            item.moveBookmark()
        }
        return saveSitting(session, seconds: seconds, units: isRepeat ? 0 : progress.gained, of: item)
    }

    /// A book that is known only from its file
    func addBook(_ draft: BookDraft, title: String, author: String?) throws -> LibraryItem {
        let media = Media(sourceId: BookOrigin.file.sourceId, type: .book, name: title, creator: author, overview: draft.overview)
        let item = LibraryItem(from: media)
        try attach(draft, to: item)
        item.move(to: .planned)
        insert(item)
        saveNow()
        return item
    }
}
