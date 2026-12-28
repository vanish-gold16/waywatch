//
//  ReaderView.swift
//  waywatch
//
//  Reads chapters one after another and keeps the journal meanwhile:
//  the time, the finished chapters and the place to come back to
//
import SwiftData
import SwiftUI

/// Where to open the reader
struct ReadingStart: Identifiable {
    /// from the first to the last
    let chapters: [Chapter]
    let chapter: Chapter
    var position: Double = 0
    /// Only to look at a note, so the place to go on from has to stay where it is
    var isVisit = false

    var id: Int { chapter.id }
}

enum ReaderMode: String, CaseIterable, Identifiable {
    case automatic = "Automatic"
    case strip = "Strip"
    case rightToLeft = "Right to Left"
    case leftToRight = "Left to Right"

    var id: Self { self }

    var icon: String {
        switch self {
        case .automatic: "wand.and.sparkles"
        case .strip: "arrow.down"
        case .rightToLeft: "arrow.left"
        case .leftToRight: "arrow.right"
        }
    }

    /// Webtoons are drawn as one long strip, and their pages are much higher than wide
    func resolved(for pages: [Page], on site: ReadingSite) -> ReaderMode {
        guard self == .automatic else { return self }
        let long = pages.count { $0.height > $0.width * 2 }
        if long * 2 > pages.count { return .strip }
        return site == .mangaLib ? .rightToLeft : .leftToRight
    }

    /// Manga and comics are read in opposite directions, so what is chosen for one doesn't
    /// change the other
    static func key(for site: ReadingSite) -> String {
        switch site {
        case .mangaLib: "readerMode"
        case .uniComics: "comicReaderMode"
        }
    }
}

struct ReaderView: View {

    let item: LibraryItem
    let link: ReadingLink
    let chapters: [Chapter]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage private var mode: ReaderMode

    @State private var chapter: Chapter
    /// The part of the chapter behind, from 0 to 1
    @State private var position: Double
    /// The chapter where a note was opened, until the user goes on to another one
    @State private var visited: Chapter.ID?
    @State private var noting: NotePlace?
    @State private var commenting: CommentPlace?
    /// a new value opens the pages again, at `position`
    @State private var jumps = 0
    @State private var content: Content?
    @State private var failure: String?
    /// a new value loads the chapter again
    @State private var attempt = 0
    @State private var areControlsVisible = true

    @State private var clock = ReadingClock()
    @State private var session: Session?
    @State private var finishedCount = 0
    /// `clock.seconds` at the last writing
    @State private var writtenSeconds = 0.0
    @State private var dimming: Task<Void, Never>?

    private struct Content {
        let pages: [Page]
        let images: PageImages
    }

    init(item: LibraryItem, link: ReadingLink, start: ReadingStart) {
        self.item = item
        self.link = link
        self.chapters = start.chapters
        _mode = AppStorage(wrappedValue: .automatic, ReaderMode.key(for: link.site))
        _chapter = State(initialValue: start.chapter)
        _position = State(initialValue: start.position)
        _visited = State(initialValue: start.isVisit ? start.chapter.id : nil)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let content {
                pages(of: content)
                    .id("\(chapter.id)-\(mode.rawValue)-\(jumps)")
            } else if let failure {
                failureView(failure)
            } else {
                ProgressView()
                    .controlSize(.large)
            }
        }
        .overlay(alignment: .top) { if areControlsVisible { topBar } }
        .overlay(alignment: .bottom) { if areControlsVisible, content != nil || failure != nil { bottomBar } }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!areControlsVisible)
        .persistentSystemOverlays(areControlsVisible ? .automatic : .hidden)
        .sheet(item: $noting, onDismiss: signOfLife) { place in
            NoteSheet(item: item, place: place, notes: notes) { note in
                savePlace()
                visited = chapter.id
                position = note.position
                jumps += 1
            }
            .preferredColorScheme(.dark)
        }
        .sheet(item: $commenting, onDismiss: signOfLife) { place in
            CommentsSheet(item: item, place: place)
                .preferredColorScheme(.dark)
        }
        .task(id: "\(chapter.id)-\(attempt)") { await load() }
        .onChange(of: position) {
            signOfLife()
            // pages turn to the end as a whole; in the strip `end` itself reports that it is seen
            if position >= 1 { finish() }
            // a crash in the middle must not take the whole evening with it
            if clock.seconds - writtenSeconds >= 60 { save() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { signOfLife() } else { stop() }
        }
        .onAppear { signOfLife() }
        .onDisappear {
            stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    @ViewBuilder
    private func pages(of content: Content) -> some View {
        let toggleControls = { withAnimation(.snappy) { areControlsVisible.toggle() } }
        let hideControls = { withAnimation(.snappy) { areControlsVisible = false } }
        switch mode.resolved(for: content.pages, on: link.site) {
        case .strip, .automatic:
            StripReader(pages: content.pages, images: content.images, position: $position, onTap: toggleControls, onMove: hideControls) { end }
        case .rightToLeft:
            PagedReader(pages: content.pages, images: content.images, isReversed: true, position: $position, onTap: toggleControls, onMove: hideControls) { end }
        case .leftToRight:
            PagedReader(pages: content.pages, images: content.images, isReversed: false, position: $position, onTap: toggleControls, onMove: hideControls) { end }
        }
    }

    // MARK: - Around the pages

    /// Pages are mostly white, and clear glass on white leaves white icons invisible
    private static let glass = Glass.regular.tint(.black.opacity(0.55)).interactive()

    private var topBar: some View {
        HStack {
            Button("Close", systemImage: "xmark") { dismiss() }
            Spacer()
            VStack(spacing: 0) {
                Text(chapter.title)
                    .font(.headline)
                if let name = chapter.name {
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, Waywatch.Space.x4)
            .padding(.vertical, Waywatch.Space.x2)
            .glassEffect(Self.glass)
            Spacer()
            Menu("Layout", systemImage: "book.pages") {
                Picker("Layout", selection: $mode) {
                    ForEach(ReaderMode.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass(Self.glass))
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .padding(.horizontal, Waywatch.Space.x4)
        .transition(.opacity)
    }

    private var bottomBar: some View {
        HStack {
            Button("Previous \(link.site.unit.capitalized)", systemImage: "chevron.backward.2") { if let previous { open(previous) } }
                .disabled(previous == nil)
            Spacer()
            if let count = content?.pages.count {
                // a little more, because 1 / 49 * 49 is a little less than 1
                let page = min(Int(position * Double(count) + 0.001) + 1, count)
                Text("\(page) of \(count)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .padding(.horizontal, Waywatch.Space.x4)
                    .padding(.vertical, Waywatch.Space.x2)
                    .glassEffect(Self.glass)
                let written = notes.filter { $0.page == page }
                Button(written.buttonTitle, systemImage: written.buttonIcon) {
                    noting = NotePlace(chapter, page: page, position: position)
                }
                // behind the last page there is nothing left to give away
                CommentsButton(type: item.type) { readComments(page: position < 1 ? content?.pages[page - 1].number : nil) }
            }
            Spacer()
            Button("Next \(link.site.unit.capitalized)", systemImage: "chevron.forward.2") { if let next { open(next) } }
                .disabled(next == nil)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass(Self.glass))
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .padding(.horizontal, Waywatch.Space.x4)
        .transition(.opacity)
    }

    /// After the last page. Seeing it is what makes the chapter read
    private var end: some View {
        VStack(spacing: Waywatch.Space.x4) {
            Image(systemName: "checkmark.circle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("End of \(chapter.title)")
                .font(.title2.bold())
            if let next {
                Button("Read \(next.title)") { open(next) }
                    .buttonStyle(.glassProminent)
            } else {
                Text("This is the last open \(link.site.unit).")
                    .foregroundStyle(.secondary)
                Button("Close") { dismiss() }
                    .buttonStyle(.glass)
            }
            CommentsButton(type: item.type) { readComments(page: nil) }
                .buttonStyle(.glass)
        }
        .controlSize(.large)
        .padding(.vertical, 80)
        .frame(maxWidth: .infinity)
        .onScrollVisibilityChange(threshold: 0.4) { if $0 { finish() } }
    }

    private func failureView(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Can't open the \(link.site.unit)", systemImage: "book.closed")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") {
                failure = nil
                attempt += 1
            }
            .buttonStyle(.glass)
        }
    }

    // MARK: - Chapters

    private var place: Int? { chapters.firstIndex { $0.id == chapter.id } }
    private var next: Chapter? { place.flatMap { chapters[($0 + 1)...].first { !$0.isLocked } } }
    private var previous: Chapter? { place.flatMap { chapters[..<$0].last { !$0.isLocked } } }

    private var notes: [Note] { item.notes(among: chapters)[chapter.id] ?? [] }

    /// This isn't reading the chapter any more, so the clock waits
    private func readComments(page: Int?) {
        clock.pause()
        commenting = .chapter(chapter, page: page)
    }

    private func open(_ other: Chapter) {
        visited = nil
        content = nil
        failure = nil
        position = 0
        chapter = other
        areControlsVisible = true
    }

    private func load() async {
        guard content == nil else { return }
        do {
            let pages = try await ReadingStore.pages(of: chapter, in: link)
            guard !Task.isCancelled else { return }
            content = Content(pages: pages, images: PageImages(chapter: chapter, link: link))
            // only now: a chapter that didn't open must not take the place of the one before
            savePlace()
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func finish() {
        if modelContext.finish(chapter, in: chapters, of: item) { finishedCount += 1 }
        clock.touch()
        writeDown()
    }

    // MARK: - Journal

    private func signOfLife() {
        clock.touch()
        // reading a full page takes longer than the phone waits before it locks,
        // but a forgotten one still has to go to sleep
        UIApplication.shared.isIdleTimerDisabled = true
        dimming?.cancel()
        dimming = Task {
            try? await Task.sleep(for: .seconds(ReadingClock.readerPatience))
            if !Task.isCancelled { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    private func stop() {
        dimming?.cancel()
        clock.pause()
        save()
    }

    private func save() {
        if content != nil { savePlace() }
        writeDown()
    }

    /// From a note it can only go forward
    private func savePlace() {
        if visited == chapter.id, let place = item.openChapter, place != chapter.id || position < item.openPosition { return }
        modelContext.savePlace(position, in: chapter, of: item)
    }

    private func writeDown() {
        writtenSeconds = clock.seconds
        session = modelContext.saveSitting(session, seconds: Int(clock.seconds), units: finishedCount, of: item)
    }
}
