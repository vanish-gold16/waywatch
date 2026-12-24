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

    /// The progress and the journal stay
    func deleteBookFile(of item: LibraryItem) {
        BookStore.shared.deleteFile(of: item.sourceId)
        item.moveBookmark()
        saveNow()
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
