//
//  DownloadsView.swift
//  waywatch
//
//  What takes the space on the phone, the biggest first
//
import SwiftData
import SwiftUI

struct DownloadsView: View {

    @Query private var items: [LibraryItem]

    /// nil until counted
    @State private var sizes: [PersistentIdentifier: Int]?

    var body: some View {
        let visible = items.filter { (sizes?[$0.persistentModelID] ?? 0) > 0 }
            .sorted { sizes![$0.persistentModelID]! > sizes![$1.persistentModelID]! }

        List {
            QueueRow(queue: EpisodeDownloads.shared.queue, unit: "episode")
            QueueRow(queue: ChapterDownloads.shared.queue, unit: chapterUnit)
            ForEach(visible) { item in
                NavigationLink(value: item.media) {
                    HStack {
                        MediaRow(media: item.media)
                        Spacer()
                        Text(sizes![item.persistentModelID]!.fileSize)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("Delete", systemImage: "trash", role: .destructive) { deleteDownloads(of: item) }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if sizes == nil {
                ProgressView()
            } else if visible.isEmpty, EpisodeDownloads.shared.queue.jobs.isEmpty, ChapterDownloads.shared.queue.jobs.isEmpty {
                ContentUnavailableView("Nothing downloaded", systemImage: "arrow.down.circle",
                                       description: Text("Chapters, issues and episodes are downloaded from their lists."))
            }
        }
        .navigationTitle("Downloads")
        // counted again after everything that arrives
        .task(id: [EpisodeDownloads.shared.queue.jobs.count, ChapterDownloads.shared.queue.jobs.count]) { await count() }
    }

    /// Manga and comics wait in one queue
    private var chapterUnit: String {
        let units = Set(ChapterDownloads.shared.queue.jobs.map(\.link.site.unit))
        return units.count == 1 ? units.first! : "download"
    }

    private func count() async {
        var sizes: [PersistentIdentifier: Int] = [:]
        for item in items {
            let places = item.downloads
            if !places.isEmpty { sizes[item.persistentModelID] = await DiskSpace.size(of: places) }
        }
        self.sizes = sizes
    }

    /// The link, the progress and the marks stay
    private func deleteDownloads(of item: LibraryItem) {
        if let link = item.readingLink { ChapterDownloads.shared.deleteAll(of: link) }
        if let release = item.releaseId { EpisodeDownloads.shared.deleteAll(of: release) }
        sizes?[item.persistentModelID] = nil
    }
}

/// What is on its way, and why it has stopped
private struct QueueRow<Job: Codable & Equatable>: View {

    let queue: DownloadQueue<Job>
    let unit: String

    var body: some View {
        if !queue.jobs.isEmpty {
            VStack(alignment: .leading, spacing: Waywatch.Space.x2) {
                Text("\(queue.jobs.count) \(unit)\(queue.jobs.count == 1 ? "" : "s") on the way")
                    .font(.headline)
                ProgressView(value: queue.progress)
            }
        }
        DownloadFailure(queue: queue)
    }
}
