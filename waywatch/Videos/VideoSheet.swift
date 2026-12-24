//
//  VideoSheet.swift
//  waywatch
//
//  What is it? The user finds the work in the catalog by hand: the name of a file is only good
//  enough to start the search with
//
import SwiftData
import SwiftUI

struct VideoSheet: View {

    /// Either a new file, or a work that has files already
    private let draft: VideoDraft?
    private let item: LibraryItem?
    /// The work that has got the file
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
    @State private var isChosen = false

    /// Of a file that is new to the app
    private static let types: [MediaType] = [.movie, .show, .anime]

    init(draft: VideoDraft, onChoose: @escaping (Media) -> Void) {
        // only anime puts the name of the team first: "[Team] Frieren - 05"
        let type: MediaType = draft.fileName.hasPrefix("[") ? .anime : draft.name.episode == nil ? .movie : .show
        self.init(draft: draft, item: nil, type: type, title: Self.title(of: draft, as: type), onChoose: onChoose)
    }

    init(item: LibraryItem, onChoose: @escaping (Media) -> Void) {
        // the name of a wrong work is no help
        let title = item.media.isOwnMovie ? item.name : Self.fileName(of: item).title
        self.init(draft: nil, item: item, type: item.type, title: title, onChoose: onChoose)
    }

    private init(draft: VideoDraft?, item: LibraryItem?, type: MediaType, title: String, onChoose: @escaping (Media) -> Void) {
        self.draft = draft
        self.item = item
        self.onChoose = onChoose
        _type = State(initialValue: type)
        _text = State(initialValue: title)
        _query = State(initialValue: title)
    }

    private static func fileName(of item: LibraryItem) -> VideoName {
        VideoName(item.videos.first.map(VideoStore.ownName) ?? item.name, isEpisode: item.type.hasEpisodes)
    }

    var body: some View {
        NavigationStack {
            List {
                if let draft {
                    Section { DraftRow(draft: draft) }
                    Picker("Type", selection: $type) {
                        ForEach(Self.types) { Text($0.pluralTitle).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section("In the Catalog") { results }
                if let draft, let name, type == .movie {
                    Section {
                        Button("Add as “\(name)”", systemImage: "plus") { finish(with: modelContext.addOwnMovie(draft, named: name)) }
                    } footer: {
                        Text("For a movie the catalog doesn’t have. It can still be looked for later.")
                    }
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title")
            .onSubmit(of: .search) { if let name { query = name } }
            .navigationTitle(item == nil ? "What Is It?" : "Which \(type.title) Is It?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
            .confirmationDialog(question, isPresented: Binding { doubtful != nil } set: { if !$0 { doubtful = nil } },
                                titleVisibility: .visible, presenting: doubtful) { work in
                Button("\(hasFiles(work) ? "Replace" : "Move") the \(files)", role: hasFiles(work) ? .destructive : nil) { choose(work) }
            } message: { work in
                Text(consequences(for: work))
            }
        }
        .onChange(of: type) { old, new in
            // "Frieren - 05" is a title of a movie, and an episode is called "Frieren". What the user has typed stays
            guard let draft, text == Self.title(of: draft, as: old) else { return }
            text = Self.title(of: draft, as: new)
            query = text
        }
        .task(id: [type.rawValue, query]) { await search() }
        .onDisappear { if !isChosen { draft?.discard() } }
    }

    private static func title(of draft: VideoDraft, as type: MediaType) -> String {
        VideoName(draft.fileName, isEpisode: type.hasEpisodes).title
    }

    @ViewBuilder
    private var results: some View {
        if let failure {
            Label(failure, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        } else if let found {
            let saved = items.byMediaId
            ForEach(found) { work in
                if let draft, work.type.hasEpisodes {
                    NavigationLink {
                        EpisodeFilesForm(media: work, urls: [draft.url]) { finish(with: work) }
                    } label: {
                        row(for: work, status: saved[work.id]?.status)
                    }
                } else {
                    Button {
                        if hasFiles(work) || item?.media.isOwnMovie == false { doubtful = work } else { choose(work) }
                    } label: {
                        row(for: work, status: saved[work.id]?.status)
                    }
                    .buttonStyle(.plain)
                }
            }
            if found.isEmpty {
                // the work that has the files now is left out
                Text("Nothing \(item?.media.isOwnMovie == false ? "else " : "")found for “\(query)”. Try another title, or only a part of it.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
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

    private var name: String? { text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }

    // MARK: - Choosing

    /// Of the file that is looked for, or of those that move
    private var files: String { item.map(\.videos.count) ?? 1 == 1 ? "File" : "Files" }

    private var question: String { "Give the \(files.lowercased()) to \(doubtful?.name ?? "")?" }

    private func hasFiles(_ work: Media) -> Bool {
        !VideoStore.shared.videos(of: work.id).isEmpty || !VideoImports.shared.jobs(of: work.id).isEmpty
    }

    private func consequences(for work: Media) -> String {
        var words: [String] = []
        if hasFiles(work) {
            words.append(work.type == .movie
                ? "The file it has now will be deleted, and the app can’t download it again."
                : "The files it has now will be deleted, and the app can’t download them again.")
        }
        if let item, !item.media.isOwnMovie {
            words.append("\(item.name) stays in your library without \(files == "File" ? "a file" : "files").")
        }
        return words.joined(separator: " ")
    }

    private func choose(_ work: Media) {
        do {
            if let draft { modelContext.give([(draft, .movie)], to: work) } else if let item { try modelContext.moveVideos(of: item, to: work) }
            finish(with: work)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func finish(with work: Media) {
        isChosen = true
        dismiss()
        onChoose(work)
    }

    private func search() async {
        found = nil
        failure = nil
        do {
            var found = try await Catalog.search(query, type: type)
            var year = draft?.name.year ?? item.flatMap { $0.media.isOwnMovie ? $0.year : Self.fileName(of: $0).year }
            // the catalog takes "dune 1984" for a title, and sometimes it is one
            if let typed = query.wholeMatch(of: /(.+)\s\(?((?:19|20)\d\d)\)?/) {
                found += try await Catalog.search(String(typed.1), type: type)
                year = Int(typed.2)
            }
            guard !Task.isCancelled else { return }
            // a year apart: a movie can come to a festival first
            let isRight = { (work: Media) in if let year, let other = work.year { abs(year - other) <= 1 } else { false } }
            var seen = Set([item?.media.id])
            found = found.filter { seen.insert($0.id).inserted }
            self.found = found.filter(isRight) + found.filter { !isRight($0) }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

/// What the file tells about itself
private struct DraftRow: View {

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
