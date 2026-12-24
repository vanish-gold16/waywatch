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
    /// Where the list comes from. The menu changes it without leaving the screen
    @State var release: ReleaseLink

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @AppStorage(VideoQuality.key) private var quality = VideoQuality.usual

    @State private var episodes: [Episode]?
    @State private var failure: String?
    /// the site where the work is being looked for
    @State private var wantedSite: WatchingSite?
    @State private var isLinking = false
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
                                Watching.play(episode, at: second, in: episodes, of: item, context: modelContext)
                            } label: {
                                row(for: episode, isWatched: item.isWatched(episode, in: episodes))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { marks(for: episode, in: episodes) }
                            if release.site.canDownload { downloadButton(for: episode) }
                        }
                    }
                    if let expected = item.episodesExpected, !episodes.isEmpty, episodes.count < expected {
                        remark(about: episodes.count, of: item.releasedCount ?? expected)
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
                                       description: Text("\(release.site.title) has this title, but nothing to watch in it."))
            }
        }
        .navigationTitle("Episodes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if wantedSite != nil {
                ProgressView()
            } else {
                Menu("More", systemImage: "ellipsis") {
                    if release.site.canDownload { offlineActions }
                    Picker("Source", systemImage: "globe", selection: Binding { release.site } set: { wantedSite = $0 }) {
                        ForEach(WatchingSite.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    Button("Unlink from \(release.site.title)", systemImage: "personalhotspot.slash", role: .destructive) {
                        isUnlinking = true
                    }
                }
            }
        }
        .confirmationDialog("Delete all downloaded episodes?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { downloads.deleteAll(of: release.id) }
        } message: {
            Text("They can be downloaded again while the site has them.")
        }
        .confirmationDialog("Unlink from \(release.site.title)?", isPresented: $isUnlinking, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                modelContext.unlink(item)
                if item.release == nil { dismiss() }
            }
        } message: {
            Text(size > 0 ? "Downloaded episodes are deleted. The progress and the time stay." : "The progress and the time stay.")
        }
        .sheet(isPresented: $isLinking) { ReleaseSheet(item: item, site: otherSite) }
        .onChange(of: item.release) {
            if let current = item.release { release = current }
        }
        .task(id: wantedSite) {
            if let wantedSite { await use(wantedSite) }
        }
        .task(id: savedCount) { size = await DiskSpace.size(of: release.site.canDownload ? WatchingStore.videos(of: release.id) : []) }
        .refreshable { await load() }
        .task(id: release) { await open() }
    }

    @ViewBuilder
    private var offlineActions: some View {
        Section(size > 0 ? "On This iPhone: \(size.fileSize)" : "Offline") {
            let next = nextToDownload
            ForEach([3, 12], id: \.self) { count in
                Button("Download Next \(count)", systemImage: "arrow.down.circle") {
                    downloads.add(next.prefix(count), of: release.id)
                }
                .disabled(next.isEmpty)
            }
            Button("Delete Watched Episodes", systemImage: "checkmark.circle") {
                downloads.delete((episodes ?? []).filter { item.isWatched($0, in: episodes ?? []) }, of: release.id)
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
    }

    /// A dub can stop halfway, better to know it before the first episode
    private func remark(about count: Int, of whole: Int) -> some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x2) {
            Text("\(release.site.title) has \(count) of \(whole) episodes.")
                .foregroundStyle(.secondary)
            Button("Look on \(otherSite.title)") { wantedSite = otherSite }
                .buttonStyle(.borderless)
                .disabled(wantedSite != nil)
        }
        .font(.subheadline)
        .listRowSeparator(.hidden, edges: .bottom)
    }

    private func row(for episode: Episode, isWatched: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(episode.title)
                    .font(.headline)
                    .foregroundStyle(isWatched ? .secondary : .primary)
                let about = [episode.seconds.map { Int($0).timeSpent }, episode.note, episode.name].compactMap(\.self)
                if !about.isEmpty {
                    Text(about.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if episode.id == item.openEpisode, item.openSecond > 0,
                   let seconds = episode.seconds ?? item.unitMinutes.map({ Double($0 * 60) }) {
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
        DownloadButton(status: downloads.status(of: episode, of: release.id)) {
            downloads.add([episode], of: release.id)
        } cancel: {
            downloads.cancel(episode, of: release.id)
        } delete: {
            downloads.delete([episode], of: release.id)
        }
    }

    /// Only the first site has downloads, the other one never finds its episodes among them
    private var savedCount: Int { (episodes ?? []).count { downloads.isSaved($0, of: release.id) } }

    /// Episodes after the place where the user is, without those already here or on the way
    private var nextToDownload: [Episode] {
        guard let episodes, let first = item.nextEpisode(in: episodes)?.episode,
              let place = episodes.firstIndex(of: first) else { return [] }
        return episodes[place...].filter { !downloads.isSaved($0, of: release.id) && !downloads.isWaiting($0) }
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

    // MARK: - Sites

    private var otherSite: WatchingSite { release.site == .aniLibria ? .animeLib : .aniLibria }

    private func use(_ site: WatchingSite) async {
        defer { wantedSite = nil }
        do {
            if let known = item.release(on: site) {
                modelContext.watch(item, on: known)
            } else if let found = try await Watching.find(item, on: site) {
                modelContext.watch(item, on: found)
            } else {
                isLinking = true
            }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func open() async {
        episodes = WatchingStore.episodes(of: release)
        failure = nil
        if release.site.canDownload { downloads.refresh(release.id) }
        if episodes == nil || !WatchingStore.isFresh(release) { await load() }
    }

    private func load() async {
        do {
            let fresh = try await release.site.source.episodes(of: release.id)
            guard !Task.isCancelled else { return }
            episodes = fresh
            failure = nil
            try WatchingStore.save(fresh, of: release)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
