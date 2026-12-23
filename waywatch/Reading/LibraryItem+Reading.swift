//
//  LibraryItem+Reading.swift
//  waywatch
//
//  What the reader writes into the library
//
import Foundation
import SwiftData

extension ModelContext {

    /// nil unlinks. The progress stays, but marks on chapters belong to the site and go away
    func link(_ item: LibraryItem, to slug: String?) {
        guard slug != item.readingSlug else { return }
        if let old = item.readingSlug { ReadingStore.deleteEverything(of: old) }
        item.readingSlug = slug
        item.readChapters = []
        saveNow()
    }

    /// Marks by hand: they move the progress but take no time
    func setRead(_ isRead: Bool, _ chapters: some Collection<Chapter>, of item: LibraryItem) {
        let ids = Set(chapters.map(\.id))
        item.readChapters.removeAll { ids.contains($0) }
        if isRead {
            item.readChapters += chapters.filter { !$0.isLocked }.map(\.id)
            item.advance(to: chapters)
            if item.status == .planned { item.move(to: .progress) }
        }
        saveNow()
    }
}

extension LibraryItem {
    /// Progress is the number of the last chapter and not the count of marks: "10.5" is an
    /// extra, and earlier chapters could have been read somewhere else
    func advance(to chapters: some Collection<Chapter>) {
        let last = chapters.compactMap { Double($0.number) }.max().map { Int($0) } ?? 0
        progress = max(progress, last)
    }
}
