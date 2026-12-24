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
        if let old = item.readingSlug { forgetFiles(of: old) }
        item.readingSlug = slug
        item.readChapters = []
        item.openChapter = nil
        item.openPosition = 0
        saveNow()
    }

    /// Downloads first: a chapter on its way would create the folder again
    func forgetFiles(of slug: String) {
        Downloads.shared.cancelAll(of: slug)
        ReadingStore.deleteEverything(of: slug)
    }

    func savePlace(_ position: Double, in chapter: Chapter, of item: LibraryItem) {
        item.openChapter = chapter.id
        item.openPosition = position
        saveNow()
    }

    /// The chapter was read to its end. Returns false when it isn't the first time
    func finish(_ chapter: Chapter, of item: LibraryItem) -> Bool {
        guard !item.readChapters.contains(chapter.id) else { return false }
        item.readChapters.append(chapter.id)
        item.advance(to: [chapter])
        if let unitCount = item.unitCount, item.progress >= unitCount {
            if item.status != .completed { item.move(to: .completed) }
        } else if item.status != .progress, item.status != .completed {
            item.move(to: .progress)
        }
        saveNow()
        return true
    }

    /// Writes the sitting down, or brings the one already written up to date.
    /// Unlike `log`, leaves the progress alone: `finish` has moved it
    func saveReading(_ session: Session?, seconds: Int, units: Int, of item: LibraryItem) -> Session? {
        // a chapter opened by mistake is not a sitting
        guard seconds >= 20 || units > 0 else { return session }
        if let session {
            session.seconds = seconds
            session.units = units
            saveNow()
            return session
        }
        let session = Session(date: .now.addingTimeInterval(TimeInterval(-seconds)), seconds: seconds, units: units)
        insert(session)
        // the last chapter finishes the work before this evening is written down
        session.isRepeat = units == 0 && item.isRepeat(on: session.date)
        session.item = item
        if item.status == .planned || item.status == .onHold { item.move(to: .progress) }
        saveNow()
        return session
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

    /// What the big button opens: the chapter left in the middle, or the first one ahead
    func nextChapter(in chapters: [Chapter]) -> ReadingStart? {
        let ahead: ArraySlice<Chapter>
        if let place = chapters.firstIndex(where: { $0.id == openChapter }) {
            let chapter = chapters[place]
            if !readChapters.contains(chapter.id), !chapter.isLocked {
                return ReadingStart(chapters: chapters, chapter: chapter, position: openPosition)
            }
            ahead = chapters[(place + 1)...]
        } else {
            // never opened here, but the progress can come from somewhere else
            let place = chapters.firstIndex { (Double($0.number) ?? 0) > Double(progress) || progress == 0 }
            ahead = place.map { chapters[$0...] } ?? []
        }
        let read = Set(readChapters)
        return ahead.first { !$0.isLocked && !read.contains($0.id) }.map { ReadingStart(chapters: chapters, chapter: $0) }
    }

    /// Progress is the number of the last chapter and not the count of marks: "10.5" is an
    /// extra, and earlier chapters could have been read somewhere else
    func advance(to chapters: some Collection<Chapter>) {
        let last = chapters.compactMap { Double($0.number) }.max().map { Int($0) } ?? 0
        progress = max(progress, last)
    }
}
