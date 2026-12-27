//
//  EpisodeFilesSection.swift
//  waywatch
//
//  The user's own episodes on the screen of a show or an anime. Needs no site, so nothing switches it off
//
import SwiftUI

struct EpisodeFilesSection: View {

    let item: LibraryItem
    /// The big button of the screen can be about this already
    let offersFiles: Bool
    @Binding var isPicking: Bool
    /// The files have turned out to belong to another work
    let onMove: (Media) -> Void

    private var imports: VideoImports { .shared }

    var body: some View {
        let episodes = item.ownEpisodes
        let waiting = imports.jobs(of: item.media.id)
        let hasEpisodes = !episodes.isEmpty || !waiting.isEmpty
        if hasEpisodes || offersFiles {
            Section("Your Files") {
                if hasEpisodes {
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
                if offersFiles { Button("Add Video Files", systemImage: "doc.badge.plus") { isPicking = true } }
            }
            .monospacedDigit()
        }
    }
}
