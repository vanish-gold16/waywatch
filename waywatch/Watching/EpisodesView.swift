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

    @AppStorage(VideoQuality.key) private var quality = VideoQuality.usual

    @State private var episodes: [Episode]?
    @State private var failure: String?
    @State private var isUnlinking = false
    @State private var isDeleting = false
    @State private var size = 0

    private var downloads: EpisodeDownloads { .shared }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let failure {
                    // the saved list stays below, so this is only a remark
                    Label(failure, systemImage: "wifi.exclamationmark")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                DownloadFailure(queue: downloads.queue)
                if let episodes {
                    ForEach(episodes) { episode in
                        HStack {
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
                            downloadButton(for: episode)
                        }
                    }
                    if let unitCount = item.unitCount, !episodes.isEmpty, episodes.count < unitCount {
                        // a dub can stop halfway, better to know it before the first episode
                        Text("AniLibria has \(episodes.count) of \(unitCount) episodes.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .listRowSeparator(.hidden, edges: .bottom)
                    }
                } else if failure == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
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
                Section(size > 0 ? "On This iPhone: \(size.fileSize)" : "Offline") {
                    let next = nextToDownload
                    ForEach([3, 12], id: \.self) { count in
                        Button("Download Next \(count)", systemImage: "arrow.down.circle") {
                            downloads.add(next.prefix(count), of: release)
                        }
                        .disabled(next.isEmpty)
                    }
                    Button("Delete Watched Episodes", systemImage: "checkmark.circle") {
                        downloads.delete((episodes ?? []).filter { item.isWatched($0, in: episodes ?? []) }, of: release)
                    }
                    .disabled(size == 0)
                    Button("Delete All Downloads", systemImage: "trash", role: .destructive) { isDeleting = true }
                        .disabled(size == 0)
                }
                // for watching as well as for downloading
                Picker("Quality", systemImage: "sparkles.tv", selection: $quality) {
                    ForEach(VideoQuality.allCases) { Text("\($0.title), about \($0.usualSize) MB").tag($0) }
                }
                .pickerStyle(.menu)
                Button("Unlink from AniLibria", systemImage: "personalhotspot.slash", role: .destructive) { isUnlinking = true }
            }
        }
        .confirmationDialog("Delete all downloaded episodes?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { downloads.deleteAll(of: release) }
        } message: {
            Text("They can be downloaded again while the site has them.")
        }
        .confirmationDialog("Unlink from AniLibria?", isPresented: $isUnlinking, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                modelContext.link(item, toRelease: nil)
                dismiss()
            }
        } message: {
            Text("Downloaded episodes are deleted. The progress and the time stay.")
        }
        .task(id: savedCount) { size = await DiskSpace.size(of: WatchingStore.videos(of: release)) }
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

    private func downloadButton(for episode: Episode) -> some View {
        DownloadButton(status: downloads.status(of: episode, of: release)) {
            downloads.add([episode], of: release)
        } cancel: {
            downloads.cancel(episode, of: release)
        } delete: {
            downloads.delete([episode], of: release)
        }
    }

    private var savedCount: Int { (episodes ?? []).count { downloads.isSaved($0, of: release) } }

    /// Episodes after the place where the user is, without those already here or on the way
    private var nextToDownload: [Episode] {
        guard let episodes, let first = item.nextEpisode(in: episodes)?.episode,
              let place = episodes.firstIndex(of: first) else { return [] }
        return episodes[place...].filter { !downloads.isSaved($0, of: release) && !downloads.isWaiting($0) }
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
        downloads.refresh(release)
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
