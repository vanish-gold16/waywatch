//
//  WatchingSection.swift
//  waywatch
//
//  The way from the detail screen into the player
//
import SwiftData
import SwiftUI

struct WatchingSection: View {

    let item: LibraryItem
    @Binding var isLinking: Bool

    @Environment(\.modelContext) private var modelContext

    @State private var episodes: [Episode] = []
    @State private var isMatching = false

    var body: some View {
        Section("Watch") {
            if let release = item.releaseId {
                if let next = item.nextEpisode(in: episodes) {
                    Button(next.second > 0 ? "Continue \(next.episode.title)" : "Watch \(next.episode.title)", systemImage: "play.fill") {
                        Player.shared.open(next.episode, at: next.second, in: episodes, of: item, context: modelContext)
                    }
                }
                NavigationLink {
                    EpisodesView(item: item, release: release)
                } label: {
                    Label("Episodes", systemImage: "list.bullet")
                }
                .task(id: release) { await loadEpisodes(of: release) }
            } else {
                Button {
                    isMatching = true
                } label: {
                    HStack {
                        Label("Find on AniLibria", systemImage: "magnifyingglass")
                        if isMatching {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isMatching)
                .task(id: isMatching) { if isMatching { await match() } }
            }
        }
    }

    /// Most titles are found without questions; for the rest the user looks through the list
    private func match() async {
        let release = try? await Watching.findRelease(for: item)
        guard !Task.isCancelled else { return }
        isMatching = false
        if let release {
            modelContext.link(item, toRelease: release.id)
        } else {
            isLinking = true
        }
    }

    private func loadEpisodes(of release: Int) async {
        episodes = WatchingStore.episodes(of: release) ?? []
        guard episodes.isEmpty || !WatchingStore.isFresh(release),
              let fresh = try? await AniLibriaClient.shared.episodes(of: release), !Task.isCancelled else { return }
        episodes = fresh
        try? WatchingStore.save(fresh, of: release)
    }
}
