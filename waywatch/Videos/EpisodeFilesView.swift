//
//  EpisodeFilesView.swift
//  waywatch
//
//  Episodes in the user's own files
//
import SwiftData
import SwiftUI

struct EpisodeFilesView: View {

    let item: LibraryItem
    let onMove: (Media) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var isPicking = false
    @State private var isPickingSubtitles = false
    @State private var isMoving = false
    @State private var isDeletingAll = false
    @State private var misnumbered: Episode?
    @State private var noting: Episode?
    @State private var commenting: CommentPlace?
    @State private var failure: String?

    private var imports: VideoImports { .shared }

    var body: some View {
        let episodes = item.ownEpisodes, notes = item.notes(among: episodes)
        let waiting = imports.jobs(of: item.media.id)
        ScrollViewReader { proxy in
            List {
                if imports.failure(of: item.media.id) != nil { DownloadFailure(queue: imports.queue) }
                if !waiting.isEmpty {
                    Section("On the Way") {
                        ForEach(waiting, id: \.self) { waitingRow(for: $0) }
                    }
                }
                ForEach(seasons(of: episodes), id: \.self) { season in
                    Section {
                        ForEach(episodes.filter { $0.season == season }) { episode in
                            EpisodeFileRow(episode: episode, episodes: episodes, item: item, hasNotes: notes[episode.id] != nil) {
                                misnumbered = episode
                            } onNote: {
                                noting = episode
                            } onComments: {
                                commenting = .episode(episode, in: episodes)
                            }
                        }
                    } header: {
                        if let season { Text(season == 0 ? "Specials" : "Season \(season)") }
                    }
                }
            }
            .listStyle(.plain)
            .onAppear {
                // a long show opens where the user is
                if let next = item.nextEpisode(in: episodes)?.episode { proxy.scrollTo(next.id, anchor: .center) }
            }
        }
        .addsSubtitles(isPicking: $isPickingSubtitles) { file in
            Subtitles.episode(for: file.lastPathComponent, among: episodes.compactMap { episode in
                item.video(of: episode).map { (episode, VideoStore.ownName(of: $0)) }
            }).map(item.videoPlace)
        }
        .overlay {
            if episodes.isEmpty, waiting.isEmpty {
                ContentUnavailableView {
                    Label("No episodes", systemImage: "play.slash")
                } actions: {
                    Button("Add Video Files") { isPicking = true }
                }
            }
        }
        .navigationTitle("Episodes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Video Files", systemImage: "plus") { isPicking = true }
            }
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Add Subtitles…", systemImage: "captions.bubble") { isPickingSubtitles = true }
                    // a file on its way would come to the old one
                    Button("Move to Another \(item.type.title)…", systemImage: "arrow.right.doc.on.clipboard") { isMoving = true }
                        .disabled(!waiting.isEmpty)
                    Button("Delete All Files", systemImage: "trash", role: .destructive) { isDeletingAll = true }
                }
                .disabled(episodes.isEmpty)
                .fileRemovalDialog(for: item, isPresented: $isDeletingAll)
            }
        }
        .addsEpisodes(to: item, isPicking: $isPicking)
        .notesSheet(for: $noting, in: episodes, of: item) { episode, second in
            modelContext.playFile(episode, at: second, in: episodes, of: item, isVisit: true)
        }
        .sheet(item: $commenting) { CommentsSheet(item: item, place: $0) }
        .sheet(isPresented: $isMoving) {
            WorkSheet(.item(item)) { media in
                dismiss()
                onMove(media)
            }
        }
        .sheet(item: $misnumbered) { episode in
            NavigationStack {
                EpisodeChoice(counts: item.episodeCounts, isAnime: item.type == .anime, episode: episode,
                              taken: (episodes + waiting.compactMap(\.episode)).filter { $0 != episode }) { renumber(episode, to: $0) }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .cancel) { misnumbered = nil }
                        }
                    }
            }
        }
        .fileFailure($failure)
    }

    /// In the order they go
    private func seasons(of episodes: [Episode]) -> [Int?] {
        episodes.reduce(into: []) { seasons, episode in
            if seasons.last != episode.season { seasons.append(episode.season) }
        }
    }

    private func waitingRow(for job: VideoImports.Job) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(job.episode?.title ?? "")
                    .font(.headline)
                Text(job.fileName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            DownloadButton(status: imports.status(of: job)) {} cancel: { imports.cancel { $0 == job.place } } delete: {}
                .accessibilityLabel("Cancel")
        }
    }

    private func renumber(_ old: Episode, to new: Episode) {
        do {
            try modelContext.renumber(old, to: new, of: item)
        } catch {
            failure = error.localizedDescription
        }
    }
}

private extension VideoImports.Job {
    var episode: Episode? { place.episode.flatMap { Episode(own: $0) } }
}

private struct EpisodeFileRow: View {

    let episode: Episode
    let episodes: [Episode]
    let item: LibraryItem
    let hasNotes: Bool
    let onRenumber: () -> Void
    let onNote: () -> Void
    let onComments: () -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var isDeleting = false
    @State private var isPicking = false
    @State private var unwanted: URL?

    var body: some View {
        let file = item.video(of: episode), subtitles = item.subtitles(of: episode)
        Button {
            modelContext.playFile(episode, at: item.place(in: episode), in: episodes, of: item)
        } label: {
            EpisodeRow(episode: episode, episodes: episodes, item: item, title: episode.titleInSeason,
                       about: file.map(VideoStore.ownName) ?? "", hasSubtitles: !subtitles.isEmpty, hasNotes: hasNotes)
        }
        .buttonStyle(.plain)
        .contextMenu {
            EpisodeMarks(episode: episode, episodes: episodes, item: item)
            Button("Notes…", systemImage: "note.text") { onNote() }
            CommentsButton(type: item.type, title: "Comments…") { onComments() }
            Button("Change Number…", systemImage: "number") { onRenumber() }
            Menu("Subtitles", systemImage: "captions.bubble") {
                SubtitlesMenu(files: subtitles, isPicking: $isPicking, unwanted: $unwanted)
            }
            if let file { ShareLink(item: file) }
            Button("Delete", systemImage: "trash", role: .destructive) { isDeleting = true }
        }
        .swipeActions(allowsFullSwipe: false) {
            // the red role would take the row away before the question is answered
            Button("Delete", systemImage: "trash") { isDeleting = true }
                .tint(.red)
        }
        .fileRemovalDialog(for: item, episode: episode, isPresented: $isDeleting)
        .addsSubtitles(isPicking: $isPicking) { _ in item.videoPlace(of: episode) }
        .subtitlesRemovalDialog(for: $unwanted)
    }
}
