//
//  OpenBook.swift
//  waywatch
//
//  A book that is open now. Readium shows the pages, and here its words become the words of the app:
//  chapters, the place to come back to and the progress. No other screen has to know about Readium
//
import Foundation
import PDFKit
import ReadiumNavigator
import ReadiumShared
import UIKit
import WebKit

@Observable
final class OpenBook: NSObject {

    struct Chapter: Identifiable {
        let id: Int
        let title: String
        /// 0 for a part of the book, 1 for a chapter in it
        let level: Int
        /// The part of the book before it. nil for a place inside of another chapter: an EPUB knows
        /// only where its files begin
        let start: Double?
        fileprivate let link: Link
    }

    struct Move: Equatable {
        var number = 0
        /// After a jump the way back is among the controls, and at the end of the book the way out
        var callsForControls = true
    }

    let chapters: [Chapter]
    /// Pages of a PDF, and drawn ones in an EPUB, always look the same
    let hasText: Bool

    private(set) var progress: BookProgress
    private(set) var move = Move()
    /// Taps in the middle of the page; those at the edges turn it
    private(set) var taps = 0

    private let publication: Publication
    private let navigator: any ViewportObservingNavigator & UIViewController
    private var epub: EPUBNavigatorViewController? { navigator as? EPUBNavigatorViewController }
    private var pdf: PDFNavigatorViewController? { navigator as? PDFNavigatorViewController }
    /// By the keys of a keyboard
    private let turning = DirectionalNavigationAdapter(pointerPolicy: .init(types: []), animatedTransition: true)
    /// nil for an EPUB
    private let pdfPageCount: Int?

    private var size = CGSize.zero
    private var textSize: Double
    private var theme: BookTheme

    /// The exact place on the screen. Kept while the text or the screen changes its size: a page starts
    /// a bit earlier there, and the book would go back with every turn of the phone
    private var place: Locator?
    /// The place left for a look somewhere else
    private var origin: Locator?
    /// Where a jump leads, or the bookmark of a book that opens. Readium says that it has got there only when
    /// the chapters around are ready too
    private var target: Locator?
    private var jumping: Task<Void, Never>?
    private var settling: Task<Void, Never>?
    private var report: Task<Void, Never>?
    private var turn: Task<Void, Never>?
    private var turnsUnderWay = 0
    /// A tap on an EPUB as the phone and as the page have seen it, see `turnIfTapped`
    private var tap: (x: CGFloat, time: Date)?
    private var release: Date?
    /// The page of an EPUB got the touch too
    private var isOnPage = false
    /// When the finger came down. By the end of a long touch there may already be a selection
    private var hadSelection = false
    /// The finger is at the edge of a PDF that isn't zoomed. There a second tap means one more page
    private var turnsAtOnce = false
    /// The last touch has called the controls or sent them away. Readium tells about the turn before it up to a second
    /// later, and that is old news then
    private var controlsTap: Date?

    /// - Parameters:
    ///   - place: made by `bookmark`, may be from another file
    ///   - part: the same in rough numbers
    ///   - reached: nil when the book is read again
    init(file: URL, place: String?, part: Double, pageCount: Int?, reached: Int?, textSize: Double, theme: BookTheme) async throws {
        let publication = try await BookOpener.open(file)
        let positions = (try? await publication.positionsByReadingOrder().get()) ?? []
        let isPDF = publication.conforms(to: .pdf)

        var start: Locator?
        if let place, let saved = try? Locator(jsonString: place), publication.linkWithHREF(saved.href) != nil {
            start = saved
        } else if part > 0 {
            start = await publication.locate(progression: min(part, 1))
        }

        if isPDF {
            navigator = try PDFNavigatorViewController(publication: publication, initialLocation: start,
                                                       config: .init(preferences: Self.pdfLook(isWide: false)))
        } else {
            navigator = try EPUBNavigatorViewController(publication: publication, initialLocation: start,
                                                        config: .init(preferences: Self.look(textSize: textSize, theme: theme)))
        }
        chapters = await Self.chapters(of: publication, positions: positions)
        hasText = !isPDF && publication.metadata.layout != .fixed
        pdfPageCount = isPDF ? positions.joined().count : nil

        let count = pageCount ?? positions.joined().count
        let opened = BookProgress(pageCount: count, reached: 0, place: start == nil ? 0 : start?.locations.totalProgression ?? part)
        progress = BookProgress(pageCount: count, reached: reached ?? opened.page, place: opened.visible.lowerBound)

        self.publication = publication
        self.place = start
        target = start
        self.textSize = textSize
        self.theme = theme
        super.init()

        epub?.delegate = self
        pdf?.delegate = self
        turning.bind(to: navigator)
    }

    /// The pages, at the moment when they come on the screen. Any earlier Readium would measure them without a window
    func makeScreen() -> UIViewController {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(didTap))
        recognizer.delegate = self
        navigator.view.addGestureRecognizer(recognizer)
        if pdf == nil {
            navigator.addObserver(ReleaseObserver { [weak self] in
                self?.release = .now
                self?.turnIfTapped()
            })
        }
        return navigator
    }

    /// What to save, for `init`
    var bookmark: String? { try? place?.jsonString() }

    /// The part of the book before the page on the screen
    var position: Double { target?.locations.totalProgression ?? progress.visible.lowerBound }

    // MARK: - Contents

    /// The chapter at this part of the book
    func chapter(at place: Double) -> Chapter? {
        var last: Chapter?
        for chapter in chapters {
            // the same tolerance as for pages, a chapter starts exactly at the start of one
            guard let start = chapter.start, start <= place + 0.0001 else { continue }
            if start >= last?.start ?? 0 { last = chapter }
        }
        return last
    }

    private static func chapters(of publication: Publication, positions: [[Locator]]) async -> [Chapter] {
        let pageCount = positions.joined().count
        var starts: [String: Double] = [:]
        for (link, places) in zip(publication.readingOrder, positions) {
            starts[link.url().normalized.string] = places.first?.locations.totalProgression
        }
        var chapters: [Chapter] = []
        var files: Set<String> = []
        func add(_ links: [Link], level: Int) {
            for link in links {
                let url = link.url()
                let start: Double?
                if publication.conforms(to: .pdf) {
                    // "publication.pdf#page=12"
                    let page = url.fragment.flatMap { Int($0.replacing("page=", with: "")) }
                    start = page.map { Double($0 - 1) / Double(max(pageCount, 1)) }
                } else {
                    // the second chapter in the same file doesn't start where the file does
                    let file = url.removingFragment().normalized.string
                    start = files.insert(file).inserted || url.fragment == nil ? starts[file] : nil
                }
                if let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty {
                    chapters.append(Chapter(id: chapters.count, title: title, level: level, start: start, link: link))
                }
                add(link.children, level: level + 1)
            }
        }
        add((try? await publication.tableOfContents().get()) ?? [], level: 0)
        return chapters
    }

    // MARK: - Jumps

    func open(_ chapter: Chapter) {
        jump { [publication] in
            var target = await publication.locate(chapter.link)
            target?.locations.totalProgression = chapter.start
            return target
        }
    }

    func open(at part: Double) {
        jump { [publication] in await publication.locate(progression: min(max(part, 0), 1)) }
    }

    /// The number of the page to return to, nil when there is nothing to return from
    var wayBack: Int? {
        if let part = origin?.locations.totalProgression {
            return progress.visible.shows(part) ? nil : progress.page(at: part) + 1
        }
        guard progress.reached > 0, progress.reached < progress.pageCount, abs(progress.page - progress.reached) > 3 else { return nil }
        return progress.reached + 1
    }

    func goBack() {
        let origin = origin
        jump { [publication, progress] in
            if let origin { return origin }
            return await publication.locate(progression: Double(progress.reached) / Double(progress.pageCount))
        }
        self.origin = nil
    }

    private func open(_ link: Link) {
        jump { [publication] in await publication.locate(link) }
    }

    private func jump(to find: @escaping () async -> Locator?) {
        if origin == nil { origin = place }
        jumping?.cancel()
        jumping = Task {
            guard let target = await find(), !Task.isCancelled else { return }
            self.target = target
            let hasGone = await go(to: target)
            // another chapter always tells about itself, but inside of this one the jump may end on the same page
            if hasGone, let place, !place.href.isEquivalentTo(target.href) { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self.target = nil }
        }
    }

    /// Readium refuses as long as the page before is still turning
    @discardableResult
    private func go(to target: Locator) async -> Bool {
        for _ in 0 ..< 20 {
            if Task.isCancelled { return false }
            if await navigator.go(to: target, options: .none) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    // MARK: - Look

    /// - Parameter theme: without `automatic`
    func apply(textSize: Double, theme: BookTheme) {
        guard hasText, textSize != self.textSize || theme != self.theme else { return }
        let isResized = textSize != self.textSize
        self.textSize = textSize
        self.theme = theme
        epub?.submitPreferences(Self.look(textSize: textSize, theme: theme))
        if isResized { settle() }
    }

    /// The phone was turned
    func fit(to size: CGSize) {
        guard size != self.size else { return }
        let wasShown = self.size != .zero
        self.size = size
        pdf?.submitPreferences(Self.pdfLook(isWide: size.width > size.height))
        if wasShown { settle() }
    }

    private static func look(textSize: Double, theme: BookTheme) -> EPUBPreferences {
        let colors: Theme = switch theme {
        case .automatic, .light: .light
        case .sepia: .sepia
        case .dark: .dark
        }
        return EPUBPreferences(fontSize: textSize, theme: colors)
    }

    /// A whole page across a phone held sideways is too small to read, so there it is as wide as the screen and scrolls
    private static func pdfLook(isWide: Bool) -> PDFPreferences {
        PDFPreferences(scroll: isWide, scrollAxis: .vertical, spread: .never)
    }

    /// Brings the same words back on the screen after everything around them has moved
    private func settle() {
        guard let place = target ?? place else { return }
        settling?.cancel()
        settling = Task {
            // the page has to start changing first
            try? await Task.sleep(for: .milliseconds(100))
            await go(to: place)
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            settling = nil
            if target != nil, let now = navigator.currentLocation {
                didMove(to: now)
            } else if let end = screen(at: place)?.upperBound {
                progress.layOut(upTo: end)
            }
        }
    }

    // MARK: - What Readium says

    private func didMove(to locator: Locator) {
        guard settling == nil, let screen = screen(at: locator) else { return }
        let hasJumped = target != nil
        target = nil
        if screen.shows(progress.visible.lowerBound) {
            // the book has just opened, or the phone was turned
            place = place ?? locator
            progress.layOut(upTo: screen.upperBound)
            return
        }
        let wasFinished = progress.isFinished
        progress.move(to: screen)
        place = locator
        if progress.hasSettled { origin = nil }
        let callsForControls = hasJumped || progress.isFinished != wasFinished
        if !callsForControls, let controlsTap, controlsTap.timeIntervalSinceNow > -1.5 { return }
        move = Move(number: move.number + 1, callsForControls: callsForControls)
    }

    /// No other place will follow this one at once. On the way to its target Readium may stop at the start of the chapter,
    /// and a PDF names all the pages that flash by, unless it was a tap that has turned one
    private func isFinal(_ locator: Locator) -> Bool {
        guard let target else { return pdf == nil || turnsUnderWay > 0 }
        guard let part = target.locations.totalProgression, let screen = screen(at: locator) else { return false }
        return screen.shows(part)
    }

    /// The part of the book on the screen
    private func screen(at locator: Locator) -> ClosedRange<Double>? {
        guard let pdfPageCount else { return navigator.viewport?.progression }
        guard let page = locator.locations.position, pdfPageCount > 0 else { return nil }
        return Double(page - 1) / Double(pdfPageCount) ... Double(page) / Double(pdfPageCount)
    }
}

extension OpenBook: EPUBNavigatorDelegate, PDFNavigatorDelegate {

    func navigator(_ navigator: any Navigator, locationDidChange locator: Locator) {
        report?.cancel()
        if isFinal(locator) { return didMove(to: locator) }
        report = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { didMove(to: locator) }
        }
    }

    func navigator(_ navigator: any Navigator, presentError error: NavigatorError) {}

    /// Goes there like from the contents, with a way back
    func navigator(_ navigator: any VisualNavigator, shouldNavigateToLink link: Link) -> Bool {
        open(link)
        return false
    }

    /// Always the same, whether the controls are on the screen or not, or the text would jump under the eyes.
    /// Sideways there is no place for both, and the controls lie on the text
    func navigatorContentInset(_ navigator: any VisualNavigator) -> UIEdgeInsets? {
        let safeArea = navigator.view.window?.safeAreaInsets ?? .zero
        if navigator.view.traitCollection.verticalSizeClass == .compact {
            return UIEdgeInsets(top: 28, left: 0, bottom: max(safeArea.bottom, 28), right: 0)
        }
        // without a notch the top is safe only as long as the status bar is there
        return UIEdgeInsets(top: max(safeArea.top, 20) + 60, left: 0, bottom: safeArea.bottom + 60, right: 0)
    }
}

// MARK: - Taps

/// Readium can turn the pages by itself, but it loses the tap of a finger that has moved by two points, and turns
/// one more page with the tap that closes a menu. In a PDF it gets only those taps that PDFKit has no use for,
/// and over the text that is every second one. The recognizer of the system does everything right
extension OpenBook: UIGestureRecognizerDelegate {

    /// The page selects words and follows links with taps of its own. A menu isn't a part of the page, and its tap goes first
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other.view?.isDescendant(of: navigator.view) == true
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        zoomsPDF(other) && !turnsAtOnce
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        zoomsPDF(other) && turnsAtOnce
    }

    private func zoomsPDF(_ recognizer: UIGestureRecognizer) -> Bool {
        pdf != nil && (recognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        controlsTap = nil
        if let view = pdf?.pdfView {
            hadSelection = view.hasSelection
            turnsAtOnce = isEdge(touch.location(in: view).x / view.bounds.width) && view.scaleFactor < view.minScaleFactor * 1.01
        } else {
            hadSelection = epub?.currentSelection != nil
            isOnPage = touch.view.map { sequence(first: $0, next: \.superview).contains { $0 is WKWebView } } ?? false
        }
        return true
    }

    @objc private func didTap(_ recognizer: UITapGestureRecognizer) {
        let x = recognizer.location(in: navigator.view).x / navigator.view.bounds.width
        if let view = pdf?.pdfView {
            if hadSelection { return view.clearSelection() }
            // a word has just been selected
            if view.hasSelection { return }
            // PDFKit follows the links by itself
            let point = recognizer.location(in: view)
            if let page = view.page(for: point, nearest: false), page.annotation(at: view.convert(point, to: page))?.type == "Link" { return }
        } else if isOnPage {
            tap = (x, .now)
            return turnIfTapped()
        } else if hadSelection {
            epub?.clearSelection()
            return
        }
        // the margins of an EPUB don't belong to its page, and one that is still turning gets no touches at all
        turn(at: x)
    }

    /// The page of an EPUB says nothing about a tap on a link or one that ends a selection. So a tap counts when
    /// both have told about it, the phone and the page, and nobody promises which of them is the first
    private func turnIfTapped() {
        guard let tap, let release, abs(tap.time.timeIntervalSince(release)) < 0.5 else { return }
        self.tap = nil
        self.release = nil
        turn(at: tap.x)
    }

    /// - Parameter x: from 0 to 1
    private func isEdge(_ x: CGFloat) -> Bool {
        !navigator.presentation.scroll && !(0.3 ..< 0.7).contains(x)
    }

    private func turn(at x: CGFloat) {
        guard isEdge(x) else {
            controlsTap = .now
            taps += 1
            return
        }
        // a finger can be quicker than the animation, and Readium doesn't turn two pages at once
        let before = turn
        let isInHurry = turnsUnderWay > 0
        turnsUnderWay += 1
        turn = Task {
            await before?.value
            let options: NavigatorGoOptions = isInHurry ? .none : .animated
            let hasTurned = x < 0.5 ? await navigator.goLeft(options: options) : await navigator.goRight(options: options)
            turnsUnderWay -= 1
            // the book is over
            if !hasTurned {
                controlsTap = .now
                move = Move(number: move.number + 1)
            }
        }
    }
}

/// A finger has left the page of an EPUB
private struct ReleaseObserver: InputObserving {

    let action: () -> Void

    func didReceive(_ event: PointerEvent) async -> Bool {
        if event.phase == .up { action() }
        return false
    }

    func didReceive(_ event: KeyEvent) async -> Bool { false }
}

private extension PDFView {

    var hasSelection: Bool { currentSelection?.string?.isEmpty == false }
}
