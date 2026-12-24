//
//  BookReaderView.swift
//  waywatch
//
//  Reads the user's own EPUB or PDF and keeps the journal meanwhile: the time, the pages
//  and the place to come back to
//
import SwiftData
import SwiftUI

/// Colors of the paper and of the text
enum BookTheme: String, CaseIterable, Identifiable {
    case automatic = "Automatic"
    case light = "Light"
    case sepia = "Sepia"
    case dark = "Dark"

    var id: Self { self }

    var icon: String {
        switch self {
        case .automatic: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .sepia: "book.closed"
        case .dark: "moon"
        }
    }

    /// Without `automatic`
    var resolved: BookTheme {
        guard self == .automatic else { return self }
        // the environment knows only the scheme that the reader itself has asked for
        let phone = UIApplication.shared.connectedScenes.first as? UIWindowScene
        return phone?.traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }

    /// The same as Readium's
    var paper: Color {
        switch self {
        case .automatic, .light: .white
        case .sepia: Color(red: 0xFA / 255, green: 0xF4 / 255, blue: 0xE8 / 255)
        case .dark: .black
        }
    }

    /// For everything around the text
    var scheme: ColorScheme { self == .dark ? .dark : .light }
}

struct BookReaderView: View {

    let item: LibraryItem
    let file: URL

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// compact when the phone is held sideways
    @Environment(\.verticalSizeClass) private var height

    /// in percent
    @AppStorage("bookTextSize") private var textSize = 100
    @AppStorage("bookTheme") private var theme = BookTheme.automatic

    @State private var book: OpenBook?
    @State private var failure: String?
    @State private var size = CGSize.zero
    @State private var areControlsVisible = true
    @State private var isShowingContents = false
    /// The slider under the finger, and until the book follows it
    @State private var dragged: Double?

    @State private var clock = ReadingClock()
    @State private var session: Session?
    /// `clock.seconds` at the last writing
    @State private var writtenSeconds = 0.0
    @State private var dimming: Task<Void, Never>?
    /// Finished before it was opened: only the time counts now
    @State private var isRepeat = false

    var body: some View {
        ZStack {
            paper
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .ignoresSafeArea()
            if let book {
                BookPages(book: book)
                    .ignoresSafeArea()
                if book.hasText, !areControlsVisible { margins(of: book) }
            } else if let failure {
                ContentUnavailableView("Can’t Open the Book", systemImage: "book.closed", description: Text(failure))
            } else {
                ProgressView()
                    .controlSize(.large)
            }
        }
        .overlay(alignment: .top) { if areControlsVisible { topBar } }
        .overlay(alignment: .bottom) { if areControlsVisible, let book { bottomBar(of: book) } }
        .statusBarHidden(!areControlsVisible)
        .persistentSystemOverlays(areControlsVisible ? .automatic : .hidden)
        .sheet(isPresented: $isShowingContents) { if let book { ContentsView(book: book) } }
        .task { await open() }
        .onChange(of: size) { book?.fit(to: size) }
        .onChange(of: textSize) { applyLook() }
        .onChange(of: paper) { applyLook() }
        .onChange(of: book?.taps) { before, _ in
            // the first change is the book itself
            guard before != nil else { return }
            withAnimation(.snappy) { areControlsVisible.toggle() }
            signOfLife()
        }
        // the book already knows where it goes, even when that turns out to be the same page
        .onChange(of: book?.position) { dragged = nil }
        .onChange(of: book?.move) { _, move in
            withAnimation(.snappy) { areControlsVisible = move?.callsForControls ?? true }
            signOfLife()
            // a crash in the middle must not take the whole evening with it
            if clock.seconds - writtenSeconds >= 60 { save() }
        }
        .onChange(of: book?.progress.isFinished) { _, isFinished in if isFinished == true { save() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { signOfLife() } else { stop() }
        }
        .onAppear { signOfLife() }
        .onDisappear {
            stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        // never nil: after another scheme it doesn't bring the one of the phone back
        .preferredColorScheme(theme.resolved.scheme)
    }

    private var paper: Color { theme.resolved.paper }

    private func applyLook() {
        book?.apply(textSize: Double(textSize) / 100, theme: theme.resolved)
    }

    private func open() async {
        guard book == nil else { return }
        isRepeat = item.status == .completed
        do {
            let book = try await OpenBook(file: file, place: item.bookPlace, part: item.openPosition, pageCount: item.unitCount,
                                          reached: isRepeat ? nil : item.progress, textSize: Double(textSize) / 100,
                                          theme: theme.resolved)
            book.fit(to: size)
            self.book = book
            clock.touch()
        } catch {
            failure = error.localizedDescription
        }
    }

    // MARK: - Around the pages

    /// Clear glass would leave the letters of the page between those of the controls
    private var glass: Glass { .regular.tint(paper.opacity(0.7)).interactive() }

    private var topBar: some View {
        HStack {
            Button("Close", systemImage: "xmark") { dismiss() }
            Spacer()
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, Waywatch.Space.x4)
                .padding(.vertical, Waywatch.Space.x3)
                .glassEffect(glass)
            Spacer()
            if let book {
                if !book.chapters.isEmpty {
                    Button("Contents", systemImage: "list.bullet") { isShowingContents = true }
                }
                if book.hasText { textMenu }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass(glass))
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .padding(.horizontal, Waywatch.Space.x4)
        .padding(.top, height == .compact ? Waywatch.Space.x2 : 0)
        // a finger that has missed the button by a bit must not turn the page
        .contentShape(.rect)
        .transition(.opacity)
    }

    private var textMenu: some View {
        Menu("Text", systemImage: "textformat.size") {
            ControlGroup {
                Button("Smaller", systemImage: "textformat.size.smaller") { textSize -= 10 }
                    .disabled(textSize <= 60)
                Button("\(textSize) %") { textSize = 100 }
                    .accessibilityHint("Returns to 100 %")
                Button("Larger", systemImage: "textformat.size.larger") { textSize += 10 }
                    .disabled(textSize >= 300)
            }
            // several steps in a row
            .menuActionDismissBehavior(.disabled)
            Picker("Theme", selection: $theme) {
                ForEach(BookTheme.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
            }
        }
    }

    private func bottomBar(of book: OpenBook) -> some View {
        VStack(spacing: Waywatch.Space.x2) {
            Group {
                if book.progress.isFinished {
                    Button("Finished", systemImage: "checkmark.circle") { dismiss() }
                        .accessibilityHint("Closes the book")
                } else if let page = book.wayBack {
                    Button("Back to Page \(page)", systemImage: "arrow.uturn.backward") { book.goBack() }
                }
            }
            .buttonStyle(.glass(glass))
            HStack(spacing: Waywatch.Space.x3) {
                Text(pageTitle(in: book))
                Slider(value: Binding { place } set: { dragged = $0 }, in: 0 ... book.progress.lastPage) { isDragging in
                    if !isDragging, let dragged { book.open(at: dragged) }
                }
                .accessibilityLabel("Page")
                .accessibilityValue(pageTitle(in: book))
                Text(book.progress.pageCount > 0 ? "\(book.progress.pageCount)" : "100 %")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .monospacedDigit()
            .padding(.horizontal, Waywatch.Space.x4)
            .padding(.vertical, Waywatch.Space.x2)
            .glassEffect(glass)
        }
        .padding(.horizontal, Waywatch.Space.x4)
        .contentShape(.rect)
        .transition(.opacity)
    }

    /// What is left of the controls while the book is read
    private func margins(of book: OpenBook) -> some View {
        VStack {
            Text(title)
                .lineLimit(1)
            Spacer()
            Text(book.progress.pageCount > 0 ? "\(pageTitle(in: book)) of \(book.progress.pageCount)" : pageTitle(in: book))
                .monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Waywatch.Space.x6)
        .padding(.vertical, height == .compact ? Waywatch.Space.x1 : Waywatch.Space.x4)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private var place: Double { dragged ?? book?.position ?? 0 }

    private var title: String { book?.chapter(at: place)?.title ?? item.name }

    private func pageTitle(in book: OpenBook) -> String {
        book.progress.pageCount > 0 ? "\(book.progress.page(at: place) + 1)" : place.formatted(.percent.precision(.fractionLength(0)))
    }

    // MARK: - Journal

    private func signOfLife() {
        clock.touch()
        // reading a page takes longer than the phone waits before it locks,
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
        guard let book else { return }
        writtenSeconds = clock.seconds
        session = modelContext.saveReading(book.progress, at: book.bookmark, seconds: Int(clock.seconds), isRepeat: isRepeat,
                                           session: session, of: item)
    }
}

private struct BookPages: UIViewControllerRepresentable {

    let book: OpenBook

    func makeUIViewController(context: Context) -> UIViewController { book.makeScreen() }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}
