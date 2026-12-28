//
//  NotesView.swift
//  waywatch
//
//  Everything written about one work, from its beginning to its end. A tap opens the page or the moment
//
import SwiftData
import SwiftUI

/// Notes are written in the reader and in the player, so there is nothing to show before the first one
struct NotesSection: View {

    let item: LibraryItem

    var body: some View {
        if let count = item.notes?.count.nonZero {
            Section {
                NavigationLink {
                    NotesView(item: item)
                } label: {
                    LabeledContent {
                        Text(count, format: .number.locale(.interface))
                    } label: {
                        Label("Notes", systemImage: "note.text")
                    }
                }
            }
            .monospacedDigit()
        }
    }
}

struct NotesView: View {

    let item: LibraryItem

    @Environment(\.modelContext) private var modelContext

    /// What there is to open the notes in
    @State private var chapters: [Chapter] = []
    @State private var sources: [Source] = []
    @State private var reading: ReadingStart?

    private struct Source {
        let episodes: [Episode]
        let isOwnFile: Bool
    }

    private struct Part: Identifiable {
        let id: String
        let title: String
        var notes: [Note]
    }

    var body: some View {
        List(parts) { part in
            Section(part.title) {
                ForEach(part.notes) { note in NoteRow(note: note, onOpen: action(for: note)) }
            }
        }
        .monospacedDigit()
        .overlay {
            if parts.isEmpty { ContentUnavailableView("No notes", systemImage: "note.text") }
        }
        .navigationTitle("Notes")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $reading) { start in
            if let link = item.readingLink { ReaderView(item: item, link: link, start: start) }
        }
        .onAppear(perform: load)
    }

    /// One after another they are already in order, so the same chapter is never in two places
    private var parts: [Part] {
        item.sortedNotes.reduce(into: []) { parts, note in
            if parts.last?.title == note.partTitle {
                parts[parts.count - 1].notes.append(note)
            } else {
                parts.append(Part(id: "\(note.partOrder) \(note.partId)", title: note.partTitle, notes: [note]))
            }
        }
    }

    /// The saved lists are enough: a note was written in something from them
    private func load() {
        chapters = Reading.isEnabled ? item.readingLink.flatMap { ReadingStore.chapters(of: $0) } ?? [] : []
        // the user's own files go first, they need no connection
        let own = item.type == .movie ? (item.videoURL == nil ? [] : [Episode.movie]) : item.ownEpisodes
        let others = Watching.isAvailable(for: item.type) ? item.release.flatMap { WatchingStore.episodes(of: $0) } ?? [] : []
        sources = [Source(episodes: own, isOwnFile: true), Source(episodes: others, isOwnFile: false)].filter { !$0.episodes.isEmpty }
    }

    /// nil when the file or the chapter isn't there any more
    private func action(for note: Note) -> (() -> Void)? {
        if let start = item.reading(note, in: chapters) { return { reading = start } }
        for source in sources {
            guard let episode = item.episode(of: note, in: source.episodes) else { continue }
            return {
                let second = note.second ?? 0
                if source.isOwnFile {
                    modelContext.playFile(episode, at: second, in: source.episodes, of: item, isVisit: true)
                } else {
                    Watching.play(episode, at: second, in: source.episodes, of: item, isVisit: true, context: modelContext)
                }
            }
        }
        return nil
    }
}
