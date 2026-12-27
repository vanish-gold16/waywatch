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
        if let old = item.readingLink { forgetFiles(of: old) }
        item.readingSlug = slug
        item.readChapters = []
        item.openChapter = nil
        item.openPosition = 0
        saveNow()
    }

    /// Downloads first: a chapter on its way would create the folder again
    func forgetFiles(of link: ReadingLink) {
        ChapterDownloads.shared.cancelAll(of: link)
        ReadingStore.deleteEverything(of: link)
    }

    func savePlace(_ position: Double, in chapter: Chapter, of item: LibraryItem) {
        item.openChapter = chapter.id
        item.openPosition = position
        saveNow()
    }

    /// The chapter was read to its end. Returns false when it isn't the first time
    func finish(_ chapter: Chapter, in all: [Chapter], of item: LibraryItem) -> Bool {
        guard !item.readChapters.contains(chapter.id) else { return false }
        item.readChapters.append(chapter.id)
        item.advance(to: [chapter], in: all)
        if let unitCount = item.unitCount, item.progress >= unitCount {
            if item.status != .completed { item.move(to: .completed) }
        } else if item.status != .progress, item.status != .completed {
            item.move(to: .progress)
        }
        saveNow()
        return true
    }

    /// Marks by hand: they move the progress but take no time
    func setRead(_ isRead: Bool, _ chapters: some Collection<Chapter>, in all: [Chapter], of item: LibraryItem) {
        let ids = Set(chapters.map(\.id))
        item.readChapters.removeAll { ids.contains($0) }
        if isRead {
            item.readChapters += chapters.filter { !$0.isLocked }.map(\.id)
            item.advance(to: chapters, in: all)
            item.resume()
            if item.status == .planned { item.move(to: .progress) }
        }
        saveNow()
    }
}

extension LibraryItem {

    /// The title the chapters come from. Works of one type are read on one site
    var readingLink: ReadingLink? {
        guard let readingSlug, let site = ReadingSite(for: type) else { return nil }
        return ReadingLink(site: site, slug: readingSlug)
    }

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
            let place = if countsPlaces(in: chapters) {
                chapters.indices.dropFirst(progress).first
            } else {
                chapters.firstIndex { (Double($0.number) ?? 0) > Double(progress) || progress == 0 }
            }
            ahead = place.map { chapters[$0...] } ?? []
        }
        let read = Set(readChapters)
        return ahead.first { !$0.isLocked && !read.contains($0.id) }.map { ReadingStart(chapters: chapters, chapter: $0) }
    }

    /// A finished work is read again from the beginning, or from where it was left the second time
    func repeatedChapter(in chapters: [Chapter]) -> ReadingStart? {
        let open = chapters.filter { !$0.isLocked }
        guard let first = open.first else { return nil }
        // after the last one there is nowhere to go on
        guard let place = open.dropLast().first(where: { $0.id == openChapter }) else { return ReadingStart(chapters: chapters, chapter: first) }
        return ReadingStart(chapters: chapters, chapter: place, position: openPosition)
    }

    /// Progress is the number of the last chapter and not the count of marks: "10.5" is an
    /// extra, and earlier chapters could have been read somewhere else
    func advance(to chapters: some Collection<Chapter>, in all: [Chapter]) {
        let last: Int
        if countsPlaces(in: all) {
            let ids = Set(chapters.map(\.id))
            last = all.lastIndex { ids.contains($0.id) }.map { $0 + 1 } ?? 0
        } else {
            last = chapters.compactMap { Double($0.number) }.max().map { Int($0) } ?? 0
        }
        progress = max(progress, last)
    }

    /// Comics break the rule above. The catalog counts #0 and #23.1 as issues like any other, and
    /// a series can start from #600. So the place in the list stands for the number when the site
    /// has every issue, or when the numbers go past the count
    private func countsPlaces(in all: [Chapter]) -> Bool {
        guard type == .comic, let count = unitCount ?? releasedCount else { return false }
        return all.count >= count || all.contains { (Double($0.number) ?? 0) > Double(count) }
    }
}
