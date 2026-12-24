//
//  SearchView.swift
//  waywatch
//
//  One search over all sources. Every source answers on its own,
//  so a slow or broken one doesn't hold back the rest
//
import SwiftData
import SwiftUI

struct SearchView: View {

    @Query private var items: [LibraryItem]

    @State private var text = ""
    @State private var filter: MediaType?
    /// what was actually searched for; nil until the first search
    @State private var request: Request?
    @State private var answers: [MediaType: Answer] = [:]
    /// the request `answers` belong to
    @State private var answered: Request?

    var body: some View {
        NavigationStack {
            Group {
                if request == nil {
                    ContentUnavailableView("Find anything", systemImage: "magnifyingglass",
                                           description: Text("Movies, shows, anime, manga, games, albums, comics and books"))
                } else if isEverythingEmpty {
                    ContentUnavailableView.search(text: request?.text ?? "")
                } else {
                    results
                }
            }
            .navigationTitle("Search")
            .navigationDestination(for: Media.self) { MediaDetailView(media: $0) }
            .safeAreaBar(edge: .top) { TypeFilterBar(selection: $filter) }
            .searchable(text: $text, prompt: "Titles, artists and authors")
            .onSubmit(of: .search) {
                let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !query.isEmpty else { return }
                request = Request(text: query)
            }
        }
        .task(id: request) { await search() }
    }

    private var results: some View {
        List {
            ForEach(visibleTypes) { type in
                Section {
                    content(for: type)
                } header: {
                    header(for: type)
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder
    private func content(for type: MediaType) -> some View {
        switch answers[type] {
        case nil:
            ProgressView()
                .frame(maxWidth: .infinity)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        case .found(let media):
            let saved = items.byMediaId
            ForEach(filter == nil ? Array(media.prefix(Self.previewCount)) : media) { media in
                NavigationLink(value: media) {
                    HStack {
                        MediaRow(media: media)
                        Spacer()
                        addButton(for: media, item: saved[media.id])
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func header(for type: MediaType) -> some View {
        if filter == nil {
            HStack {
                Label(type.pluralTitle, systemImage: type.icon)
                Spacer()
                if case .found(let media) = answers[type], media.count > Self.previewCount {
                    Button("Show All") { withAnimation { filter = type } }
                        .font(.subheadline)
                }
            }
        }
    }

    private func addButton(for media: Media, item: LibraryItem?) -> some View {
        StatusMenu(media: media, status: item?.status) {
            Image(systemName: item?.status.icon ?? "plus.circle")
                .font(.title2)
                .foregroundStyle(item?.status.color ?? .accentColor)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(item?.status.title(for: media.type) ?? "Add to library")
    }

    // MARK: - Data

    /// Results of each type under "All", before "Show All"
    private static let previewCount = 4

    /// Under "All", types where nothing was found are hidden
    private var visibleTypes: [MediaType] {
        if let filter { return [filter] }
        return MediaType.allCases.filter { type in
            if case .found(let media) = answers[type] { !media.isEmpty } else { true }
        }
    }

    private var isEverythingEmpty: Bool {
        let types = filter.map { [$0] } ?? MediaType.allCases
        return types.allSatisfy { type in
            if case .found(let media) = answers[type] { media.isEmpty } else { false }
        }
    }

    private func search() async {
        // coming back to the tab starts the task again with the same request
        guard let request, request != answered else { return }
        answers = [:]
        await withTaskGroup { group in
            for type in MediaType.allCases {
                group.addTask {
                    let answer: Answer
                    do {
                        answer = .found(try await Catalog.search(request.text, type: type))
                    } catch {
                        answer = .failed(error.localizedDescription)
                    }
                    // Put together only here. With the wait in the middle of the pair, the optimizer
                    // of Swift 6.4 loses the type, and a Release build takes every answer for movies
                    return (type, answer)
                }
            }
            for await (type, answer) in group where !Task.isCancelled {
                answers[type] = answer
            }
        }
        if !Task.isCancelled { answered = request }
    }

    /// The id makes a repeated search for the same words a new request
    private struct Request: Equatable {
        let id = UUID()
        let text: String
    }

    private enum Answer {
        case found([Media])
        case failed(String)
    }
}

#Preview {
    SearchView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}
