//
//  EpisodesView.swift
//  waywatch
//
//  Episodes of a linked work
//
import SwiftData
import SwiftUI

struct EpisodesView: View {

    let item: LibraryItem
    let release: Int

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @AppStorage(VideoQuality.key) private var quality = VideoQuality.high

    @State private var episodes: [Episode]?
    @State private var failure: String?
    @State private var isUnlinking = false

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let failure {
                    // the saved list stays below, so this is only a remark
                    Label(failure, systemImage: "wifi.exclamationmark")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let episodes {
                    ForEach(episodes) { episode in
                        Button {
                            // an episode left in the middle opens where it was left
                            let second = episode.id == item.openEpisode ? item.openSecond : 0
                            Player.shared.open(episode, at: second, in: episodes, of: item, context: modelContext)
                        } label: {
                            row(for: episode, isWatched: item.isWatched(episode, in: episodes))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { marks(for: episode, in: episodes) }
                    }
                } else if failure == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
            .listStyle(.plain)
            .onChange(of: episodes == nil) {
                // a long series opens where the user is
                guard let episodes, let next = item.nextEpisode(in: episodes)?.episode else { return }
                proxy.scrollTo(next.id, anchor: .center)
            }
        }
        .overlay {
            if episodes?.isEmpty == true {
                ContentUnavailableView("No episodes", systemImage: "play.slash",
                                       description: Text("The site has this title, but nothing to watch in it."))
            }
        }
        .navigationTitle("Episodes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("More", systemImage: "ellipsis") {
                Picker("Quality", selection: $quality) {
                    ForEach(VideoQuality.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                Button("Unlink from AniLibria", systemImage: "personalhotspot.slash", role: .destructive) { isUnlinking = true }
            }
        }
        .confirmationDialog("Unlink from AniLibria?", isPresented: $isUnlinking, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                modelContext.link(item, toRelease: nil)
                dismiss()
            }
        } message: {
            Text("The progress and the time stay.")
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(for episode: Episode, isWatched: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(episode.title)
                    .font(.headline)
                    .foregroundStyle(isWatched ? .secondary : .primary)
                Text([episode.seconds.map { Int($0).timeSpent }, episode.name].compactMap(\.self).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if episode.id == item.openEpisode, item.openSecond > 0, let seconds = episode.seconds {
                    ProgressView(value: min(item.openSecond, seconds), total: seconds)
                }
            }
            Spacer()
            if isWatched {
                Image(systemName: "checkmark")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Watched")
            }
        }
    }

    /// The progress is one number, so a mark always covers everything before it as well
    @ViewBuilder
    private func marks(for episode: Episode, in episodes: [Episode]) -> some View {
        let unit = item.unit(of: episode, in: episodes)
        if item.isWatched(episode, in: episodes) {
            Button("Mark as Unwatched from Here", systemImage: "circle") {
                modelContext.setWatched(max(0, unit - 1), of: item)
            }
        } else {
            Button("Mark as Watched up to Here", systemImage: "checkmark.circle") {
                modelContext.setWatched(unit, of: item)
            }
        }
    }

    private func load() async {
        if episodes == nil { episodes = WatchingStore.episodes(of: release) }
        do {
            let fresh = try await AniLibriaClient.shared.episodes(of: release)
            episodes = fresh
            failure = nil
            try WatchingStore.save(fresh, of: release)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
