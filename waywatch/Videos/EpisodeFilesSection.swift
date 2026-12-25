//
//  EpisodeFilesSection.swift
//  waywatch
//
//  The user's own episodes on the screen of a show or an anime. Needs no site, so nothing switches it off
//
import SwiftData
import SwiftUI

struct EpisodeFilesSection: View {

    let item: LibraryItem
    @Binding var isPicking: Bool
    /// The files have turned out to belong to another work
    let onMove: (Media) -> Void

    @Environment(\.modelContext) private var modelContext

    private var imports: VideoImports { .shared }

    var body: some View {
        let episodes = item.ownEpisodes
        let waiting = imports.jobs(of: item.media.id)
        // anime has a section of its own for the sites
        Section(item.type == .anime ? "Your Files" : "Watch") {
            if let next = item.nextEpisode(in: episodes) {
                Button("\(next.second > 0 ? "Continue" : "Watch") \(next.episode.title)", systemImage: "play.fill") {
                    modelContext.playFile(next.episode, at: next.second, in: episodes, of: item)
                }
            }
            if !episodes.isEmpty || !waiting.isEmpty {
                NavigationLink {
                    EpisodeFilesView(item: item, onMove: onMove)
                } label: {
                    LabeledContent {
                        Text(waiting.isEmpty ? episodes.count.formatted(.number.locale(.interface)) : "\(waiting.count) on the way")
                    } label: {
                        Label("Episodes", systemImage: "list.bullet")
                    }
                }
                // for the player, which may be opened without a connection
                .task(id: episodes.count) { await EpisodeNames.shared.learn(episodes, of: item.media) }
            }
            if imports.failure(of: item.media.id) != nil { DownloadFailure(queue: imports.queue) }
            Button("Add Video Files", systemImage: "doc.badge.plus") { isPicking = true }
        }
        .monospacedDigit()
    }
}
