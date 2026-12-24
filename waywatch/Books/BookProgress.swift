//
//  BookProgress.swift
//  waywatch
//
//  What moving through a book means for its progress. A book is not only read page after page: people
//  leaf through it, look something up in the contents, peek at the ending. Only the reading counts
//
import Foundation

struct BookProgress: Equatable {

    /// The same as `LibraryItem.unitCount`; 0 while nobody knows it
    let pageCount: Int
    /// Pages behind the user, the same as `LibraryItem.progress`. Looking back doesn't lower it
    private(set) var reached: Int
    /// How many of them were added since the book was opened
    private(set) var gained = 0
    /// The last page has been read
    private(set) var isFinished = false

    /// What is on the screen, as a part of the whole book from 0 to 1
    private(set) var visible: ClosedRange<Double>

    /// Pages behind the place where the book was opened or the last jump has led
    private var start: Int
    /// Pages turned forward since then
    private var turns = 0

    init(pageCount: Int, reached: Int, place: Double) {
        self.pageCount = pageCount
        self.reached = reached
        visible = place ... place
        let page = Self.page(at: place, of: pageCount)
        // a look of a few seconds moves the bookmark and not the progress
        start = page <= reached + 3 ? min(page, reached) : page
    }

    /// Pages behind the current one
    var page: Int { page(at: visible.lowerBound) }

    func page(at place: Double) -> Int { Self.page(at: place, of: pageCount) }

    /// Where the last page begins
    var lastPage: Double { pageCount > 1 ? 1 - 1 / Double(pageCount) : 1 }

    /// Fractions are not exact, and the start of a page must not fall into the one before
    private static func page(at place: Double, of count: Int) -> Int {
        max(0, min(Int(place * Double(count) + 0.001), count - 1))
    }

    /// Several pages turned here mean that the reading goes on from this place. One or two are only a look around
    var hasSettled: Bool { turns >= 5 }

    // MARK: - Moving

    /// Another page. Whether it was turned or jumped to is seen from the distance: pages that flash by
    /// come together as one move, and nobody has read them either. A short jump is as good as reading:
    /// those pages are the next ones anyway
    mutating func move(to new: ClosedRange<Double>) {
        let gap = max(new.lowerBound - visible.upperBound, visible.lowerBound - new.upperBound)
        let screen = max(new.upperBound - new.lowerBound, visible.upperBound - visible.lowerBound)
        let isForward = new.lowerBound > visible.lowerBound
        visible = new
        if gap > screen * 3 + 0.0001 {
            turns = 0
            start = page
        } else {
            if isForward { turns += 1 }
            start = min(start, page)
        }
        count()
    }

    /// The same place with more or less around it: the text got another size, or the phone was turned
    mutating func layOut(upTo end: Double) {
        visible = visible.lowerBound ... max(visible.lowerBound, end)
        count()
    }

    private mutating func count() {
        guard start <= reached || hasSettled else { return }
        // a book of a single page is all on the screen before anyone has read it
        let isEnd = visible.upperBound > 0.9999 && visible.lowerBound > 0
        if isEnd { isFinished = true }
        let behind = isEnd ? pageCount : page
        guard behind > reached else { return }
        gained += behind - max(reached, start)
        reached = behind
    }
}

extension ClosedRange<Double> {

    /// The place is on this screen. The screen before it ends exactly there, and doesn't show it
    func shows(_ place: Double) -> Bool {
        let place = place + 0.000001
        return lowerBound <= place && place < upperBound
    }
}
