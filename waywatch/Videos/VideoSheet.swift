//
//  VideoSheet.swift
//  waywatch
//
//  What movie is it? The user finds it in the catalog by hand: the name of a file is only good
//  enough to start the search with
//
import SwiftData
import SwiftUI

struct VideoSheet: View {

    /// Either a new file, or a movie that has one already
    private let draft: VideoDraft?
    private let item: LibraryItem?
    private let year: Int?
    /// The movie that has got the file
    private let onChoose: (Media) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [LibraryItem]

    @State private var text: String
    @State private var query: String
    @State private var movies: [Media]?
    @State private var failure: String?
    /// Waits for an answer: something would be lost
    @State private var doubtful: Media?
    @State private var isChosen = false

    init(draft: VideoDraft, onChoose: @escaping (Media) -> Void) {
        self.init(draft: draft, item: nil, title: draft.name.title, year: draft.name.year, onChoose: onChoose)
    }

    init(item: LibraryItem, onChoose: @escaping (Media) -> Void) {
        // the name of a wrong movie is no help
        let name = item.media.isOwnMovie ? nil : item.videoURL.map { VideoName($0.lastPathComponent) }
        self.init(draft: nil, item: item, title: name?.title ?? item.name, year: name == nil ? item.year : name?.year, onChoose: onChoose)
    }

    private init(draft: VideoDraft?, item: LibraryItem?, title: String, year: Int?, onChoose: @escaping (Media) -> Void) {
        self.draft = draft
        self.item = item
        self.year = year
        self.onChoose = onChoose
        _text = State(initialValue: title)
        _query = State(initialValue: title)
    }

    var body: some View {
        NavigationStack {
            List {
                if let draft {
                    Section { DraftRow(draft: draft) }
                }
                Section("In the Catalog") { results }
                if let draft, let name {
                    Section {
                        Button("Add as “\(name)”", systemImage: "plus") { finish(with: modelContext.addOwnMovie(draft, named: name)) }
                    } footer: {
                        Text("For a movie the catalog doesn’t have. It can still be looked for later.")
                    }
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title")
            .onSubmit(of: .search) { if let name { query = name } }
            .navigationTitle("Which Movie Is It?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
            .confirmationDialog("Give the file to \(doubtful?.name ?? "")?", isPresented: Binding { doubtful != nil } set: { if !$0 { doubtful = nil } },
                                titleVisibility: .visible, presenting: doubtful) { movie in
                Button(hasFile(movie) ? "Replace the File" : "Move the File", role: hasFile(movie) ? .destructive : nil) { choose(movie) }
            } message: { movie in
                Text(consequences(for: movie))
            }
        }
        .task(id: query) { await search() }
        .onDisappear { if !isChosen { draft?.discard() } }
    }

    @ViewBuilder
    private var results: some View {
        if let failure {
            Label(failure, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        } else if let movies {
            let saved = items.byMediaId
            ForEach(movies) { movie in
                Button {
                    if hasFile(movie) || item?.media.isOwnMovie == false { doubtful = movie } else { choose(movie) }
                } label: {
                    HStack {
                        MediaRow(media: movie)
                        Spacer(minLength: 0)
                        if let status = saved[movie.id]?.status {
                            Image(systemName: status.icon)
                                .foregroundStyle(status.color)
                                .accessibilityLabel(status.title(for: .movie))
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if movies.isEmpty {
                Text("Nothing found for “\(query)”. Try another title, or only a part of it.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
        }
    }

    private var name: String? { text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }

    // MARK: - Choosing

    private func hasFile(_ movie: Media) -> Bool { VideoStore.shared.file(of: movie.id) != nil || VideoImports.shared.job(of: movie.id) != nil }

    private func consequences(for movie: Media) -> String {
        var words: [String] = []
        if hasFile(movie) { words.append("The file it has now is deleted, and the app can’t download it again.") }
        if let item, !item.media.isOwnMovie { words.append("\(item.name) stays in your library without a file.") }
        return words.joined(separator: " ")
    }

    private func choose(_ movie: Media) {
        do {
            if let draft { modelContext.give(draft, to: movie) } else if let item { try modelContext.moveVideo(of: item, to: movie) }
            finish(with: movie)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func finish(with movie: Media) {
        isChosen = true
        dismiss()
        onChoose(movie)
    }

    private func search() async {
        movies = nil
        failure = nil
        do {
            var found = try await Catalog.search(query, type: .movie), year = year
            // the catalog takes "dune 1984" for a title, and sometimes it is one
            if let typed = query.wholeMatch(of: /(.+)\s\(?((?:19|20)\d\d)\)?/) {
                found += try await Catalog.search(String(typed.1), type: .movie)
                year = Int(typed.2)
            }
            guard !Task.isCancelled else { return }
            // a year apart: a movie can come to a festival first
            let isRight = { (movie: Media) in if let year, let other = movie.year { abs(year - other) <= 1 } else { false } }
            var seen = Set([item?.media.id])
            found = found.filter { seen.insert($0.id).inserted }
            movies = found.filter(isRight) + found.filter { !isRight($0) }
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
