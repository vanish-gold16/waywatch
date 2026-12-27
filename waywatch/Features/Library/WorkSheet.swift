//
//  WorkSheet.swift
//  waywatch
//
//  What is it? A file belongs to a work of the catalog, and the user finds that work by hand: the name of a
//  file is only good enough to start the search with. Works for a new file, and for one that has got a record
//  of its own or has come to a wrong work
//
import SwiftData
import SwiftUI

struct WorkSheet: View {

    enum Subject {
        case video(VideoDraft)
        case book(BookDraft)
        /// A work of the library with its files
        case item(LibraryItem)
    }

    private let subject: Subject
    /// The work that has got the file. Called while the sheet is still there
    private let onChoose: (Media) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [LibraryItem]

    @State private var type: MediaType
    @State private var text: String
    @State private var query: String
    @State private var found: [Media]?
    @State private var failure: String?
    /// Waits for an answer: something would be lost
    @State private var doubtful: Media?
    /// Both records have something that only one can keep
    @State private var pair: Merge?
    @State private var isAddingOwn = false

    init(_ subject: Subject, onChoose: @escaping (Media) -> Void) {
        self.subject = subject
        self.onChoose = onChoose
        let type: MediaType = switch subject {
        // only anime puts the name of the team first: "[Team] Frieren - 05"
        case .video(let draft): draft.fileName.hasPrefix("[") ? .anime : draft.name.episode == nil ? .movie : .show
        case .book: .book
        case .item(let item): item.type
        }
        let title = Self.title(of: subject, as: type)
        _type = State(initialValue: type)
        _text = State(initialValue: title)
        _query = State(initialValue: title)
    }

    var body: some View {
        NavigationStack {
            List {
                switch subject {
                case .video(let draft): Section { VideoDraftRow(draft: draft) }
                case .book(let draft): Section { BookDraftRow(draft: draft) }
                case .item: EmptyView()
                }
                if types.count > 1 {
                    Picker("Type", selection: $type) {
                        ForEach(types) { Text($0.pluralTitle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                let known = known
                if !known.isEmpty {
                    Section("In Your Library") {
                        ForEach(known) { choice(of: $0.media, status: $0.status) }
                    }
                }
                Section("In the Catalog") { results(without: Set(known.map(\.media.id))) }
                lastResort(hasFound: !known.isEmpty || found?.isEmpty == false)
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: type == .book ? "Title or author" : "Title")
            .onSubmit(of: .search) { if let name { query = name } }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
            .navigationDestination(item: $pair) { pair in MergeForm(pair: pair, onMerge: finish) }
            .confirmationDialog(question, isPresented: Binding { doubtful != nil } set: { if !$0 { doubtful = nil } },
                                titleVisibility: .visible, presenting: doubtful) { work in
                if case .item(let item) = subject {
                    Button("Move Everything") { link(item, to: work) }
                    Button("Move Only the \(files)", role: hasFiles(work) ? .destructive : nil) { giveFiles(to: work) }
                } else {
                    Button("Replace the File", role: .destructive) { giveFiles(to: work) }
                }
            } message: { work in
                Text(consequences(for: work))
            }
        }
        .onChange(of: type) { old, new in
            // "Frieren - 05" is a title of a movie, and an episode is called "Frieren". What the user has typed stays
            guard text == Self.title(of: subject, as: old) else { return }
            text = Self.title(of: subject, as: new)
            query = text
        }
        .task(id: [type.rawValue, query]) { await search() }
    }

    private var navigationTitle: String {
        if case .item(let item) = subject { "Which \(item.type.title) Is It?" } else { "What Is It?" }
    }

    // MARK: - What is known about it

    /// What it can be
    private var types: [MediaType] {
        switch subject {
        case .video: [.movie, .show, .anime]
        case .book: [.book]
        // a movie of Japanese animation is an anime in the catalog
        case .item(let item): item.media.isOwnMovie ? [.movie, .anime] : [item.type]
        }
    }

    private static func title(of subject: Subject, as type: MediaType) -> String {
        switch subject {
        case .video(let draft): VideoName(draft.fileName, isEpisode: type.hasEpisodes).title
        case .book(let draft): draft.title.shortTitle
        case .item(let item) where item.media.isOwn: item.name.shortTitle
        // the name of a wrong work is no help
        case .item(let item): fileName(of: item)?.title ?? item.bookURL?.nameWithoutExtension.shortTitle ?? item.name
        }
    }

    private static func fileName(of item: LibraryItem) -> VideoName? {
        item.videos.first.map { VideoName(VideoStore.ownName(of: $0), isEpisode: item.type.hasEpisodes) }
    }

    private var year: Int? {
        switch subject {
        case .video(let draft): draft.name.year
        case .book: nil
        case .item(let item): item.media.isOwn ? item.year : Self.fileName(of: item)?.year
        }
    }

    private var author: String? {
        switch subject {
        case .video: nil
        case .book(let draft): draft.author
        case .item(let item): item.media.isOwn ? item.creator : nil
        }
    }

    private var item: LibraryItem? { if case .item(let item) = subject { item } else { nil } }

    private var name: String? { text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }

    /// The year can be typed after the title: "dune 1984"
    private var wanted: Media {
        let typed = type == .book ? nil : query.wholeMatch(of: /(.+)\s\(?((?:19|20)\d\d)\)?/)
        return Media(sourceId: 0, type: type, name: typed.map { String($0.1) } ?? query, creator: author, year: typed.flatMap { Int($0.2) } ?? year)
    }

    /// The user may have added the work long before the file
    private var known: [LibraryItem] {
        let wanted = wanted
        return items.filter { $0.type == type && $0.media.id != item?.media.id && $0.media.isCalled(like: wanted) }
    }

    // MARK: - Results

    @ViewBuilder
    private func results(without known: Set<String>) -> some View {
        if let failure {
            Label(failure, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        } else if let found {
            let saved = items.byMediaId
            let others = found.filter { !known.contains($0.id) }
            ForEach(others) { choice(of: $0, status: saved[$0.id]?.status) }
            if others.isEmpty {
                // the work that has the files now is left out, and those of the library are above
                Text("Nothing \(item?.media.isOwn == false || !known.isEmpty ? "else " : "")found for “\(query)”. Try another title, or only a part of it.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func choice(of work: Media, status: LibraryStatus?) -> some View {
        if case .video(let draft) = subject, work.type.hasEpisodes {
            NavigationLink {
                EpisodeFilesForm(media: work, urls: [draft.url]) { finish(with: work) }
            } label: {
                row(for: work, status: status)
            }
        } else {
            Button { choose(work) } label: { row(for: work, status: status) }
                .buttonStyle(.plain)
        }
    }

    private func row(for work: Media, status: LibraryStatus?) -> some View {
        HStack {
            MediaRow(media: work)
            Spacer(minLength: 0)
            if let status {
                Image(systemName: status.icon)
                    .foregroundStyle(status.color)
                    .accessibilityLabel(status.title(for: work.type))
            }
        }
        .contentShape(.rect)
    }

    /// A record without the catalog. Next to a list of works it looks like one more way to choose the right one,
    /// so there it is out of the way and asks again
    @ViewBuilder
    private func lastResort(hasFound: Bool) -> some View {
        if found != nil || failure != nil {
            switch subject {
            case .book(let draft):
                Section {
                    NavigationLink(hasFound ? "None of These" : "Add Without the Catalog") { OwnBookForm(draft: draft, onAdd: finish) }
                }
            case .video(let draft) where type == .movie:
                if let name {
                    Section {
                        Button(hasFound ? "None of These" : "Add as “\(name)”") {
                            if hasFound { isAddingOwn = true } else { addOwn(draft, named: name) }
                        }
                        .confirmationDialog("Add “\(name)” without the catalog?", isPresented: $isAddingOwn, titleVisibility: .visible) {
                            Button("Add as “\(name)”") { addOwn(draft, named: name) }
                        } message: {
                            Text("If the movie is in the list, choose it there, or it can get into your library twice.")
                        }
                    } footer: {
                        if !hasFound { Text("It can still be found in the catalog later. Your score and journal will stay with it.") }
                    }
                }
            case .video, .item: EmptyView()
            }
        }
    }

    // MARK: - Choosing

    private func choose(_ work: Media) {
        switch subject {
        case .video, .book: if hasFiles(work) { doubtful = work } else { giveFiles(to: work) }
        case .item(let item): if item.media.isOwn { link(item, to: work) } else { doubtful = work }
        }
    }

    /// Of the file that is looked for, or of those that move
    private var files: String { item?.type.hasEpisodes == true && item?.videos.count != 1 ? "Files" : "File" }

    private var question: String { "\(item == nil ? "Give" : "Move") the \(files.lowercased()) to \(doubtful?.name ?? "")?" }

    private func hasFiles(_ work: Media) -> Bool {
        work.type == .book
            ? BookStore.shared.file(of: work.sourceId) != nil
            : !VideoStore.shared.videos(of: work.id).isEmpty || !VideoImports.shared.jobs(of: work.id).isEmpty
    }

    private func consequences(for work: Media) -> String {
        guard let item else { return "The file it has now will be deleted, and the app can’t download it again." }
        var words = ["With everything, your status, score and journal go to \(work.name) too, and \(item.name) leaves your library."]
        if item.release != nil || item.readingLink != nil { words.append("Its links to other sites and what was downloaded from there are deleted.") }
        if hasFiles(work) {
            words.append(work.type.hasEpisodes
                ? "\(work.name) has files already. Those of the same episodes are replaced, and the app can’t download them again."
                : "\(work.name) has a file already. If only the file moves, that one is deleted, and the app can’t download it again.")
        }
        return words.joined(separator: " ")
    }

    private func link(_ item: LibraryItem, to work: Media) {
        if let known = modelContext.libraryItem(for: work), case let pair = Merge(leaving: item, staying: known), pair.needsChoice {
            self.pair = pair
        } else {
            attempt(with: work) { try modelContext.link(item, to: work) }
        }
    }

    private func giveFiles(to work: Media) {
        attempt(with: work) {
            switch subject {
            case .video(let draft): modelContext.give([(draft, .movie)], to: work)
            case .book(let draft): try modelContext.give(draft, to: work)
            case .item(let item): try modelContext.giveFiles(of: item, to: work)
            }
        }
    }

    private func addOwn(_ draft: VideoDraft, named name: String) { finish(with: modelContext.addOwnMovie(draft, named: name)) }

    private func attempt(with work: Media, _ action: () throws -> Void) {
        do {
            try action()
            finish(with: work)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func finish(with work: Media) {
        onChoose(work)
        dismiss()
    }

    // MARK: - Search

    private func search() async {
        found = nil
        failure = nil
        do {
            let wanted = wanted
            var found = try await Catalog.search(query, type: type)
            // the catalog takes "dune 1984" for a title, and sometimes it is one
            if wanted.name != query { found += try await Catalog.search(wanted.name, type: type) }
            // many books share a title, and the right one may be far down the list
            if type == .book, let author, !found.contains(where: { $0.hasCommonAuthor(with: wanted) == true }) {
                found = ((try? await Catalog.search("\(query) \(author)", type: type)) ?? []) + found
            }
            // TMDB leaves Japanese animation out, see `isAnime`
            let isThere = found.contains { $0.name.words == wanted.name.words && (wanted.year == nil || $0.year == wanted.year) }
            if type == .movie, types.contains(.anime), !isThere {
                found += ((try? await Catalog.search(wanted.name, type: .anime)) ?? []).filter { $0.name.words == wanted.name.words }
            }
            guard !Task.isCancelled else { return }
            var seen = Set([item?.media.id])
            found = found.filter { seen.insert($0.id).inserted }
            // the rest stays in the order of the catalog
            let distances = found.map { distance(from: $0, to: wanted) }
            self.found = (0...3).flatMap { distance in zip(found, distances).filter { $0.1 == distance }.map(\.0) }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    /// The author of a book and the year of a movie tell more than the title, and 0 is for all of it
    private func distance(from work: Media, to wanted: Media) -> Int {
        let isLikely = if type == .book {
            work.hasCommonAuthor(with: wanted) == true
        } else if let year = wanted.year, let other = work.year {
            // a movie can come to a festival first
            abs(year - other) <= 1
        } else {
            false
        }
        return (isLikely ? 0 : 2) + (work.name.words == wanted.name.words ? 0 : 1)
    }
}

/// What the file tells about itself
private struct VideoDraftRow: View {

    let draft: VideoDraft

    var body: some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x3) {
            if let picture = draft.facts?.picture.flatMap(UIImage.init) {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 200)
                    .clipShape(.rect(cornerRadius: Waywatch.Radius.md))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(draft.fileName)
                    .font(.headline)
                Text(draft.about)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if draft.facts?.isSoundLost == true {
                    Label("iPhone can’t play the sound of this file.", systemImage: "speaker.slash")
                        .font(.subheadline)
                }
            }
        }
    }
}

private struct BookDraftRow: View {

    let draft: BookDraft

    var body: some View {
        HStack(spacing: Waywatch.Space.x3) {
            PosterView(media: Media(sourceId: 0, type: .book, name: draft.title, poster: BookStore.cover(in: draft.folder)), height: 84)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(draft.title)
                    .font(.headline)
                    .lineLimit(2)
                if let author = draft.author {
                    Text(author)
                        .font(.subheadline)
                        .lineLimit(1)
                }
                Text(draft.about)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
