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
    @State private var sizes: Sizes?

    /// Bytes. An anime can have both
    private struct Sizes {
        var downloads: [PersistentIdentifier: Int] = [:]
        var ownFiles: [PersistentIdentifier: Int] = [:]
    }

    var body: some View {
        let downloads = biggestFirst(sizes?.downloads), ownFiles = biggestFirst(sizes?.ownFiles)
        List {
            QueueRow(queue: EpisodeDownloads.shared.queue, unit: "episode")
            QueueRow(queue: ChapterDownloads.shared.queue, unit: chapterUnit)
            QueueRow(queue: VideoImports.shared.queue, unit: "file")
            ForEach(downloads, id: \.item) { item, bytes in
                SizeRow(media: item.media, bytes: bytes)
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash", role: .destructive) { deleteDownloads(of: item) }
                    }
            }
            if !ownFiles.isEmpty {
                Section {
                    ForEach(ownFiles, id: \.item) { OwnFileRow(item: $0.item, bytes: $0.bytes) }
                } header: {
                    Text("Your Files")
                } footer: {
                    Text("What you have added yourself. The app can’t download it again. Books are in the backup of the phone, and videos are too big for it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .listSectionSeparator(.hidden, edges: .bottom)
            }
        }
        .listStyle(.plain)
        .overlay {
            if sizes == nil {
                ProgressView()
            } else if downloads.isEmpty, ownFiles.isEmpty, waiting.allSatisfy({ $0 == 0 }) {
                ContentUnavailableView("Nothing here yet", systemImage: "arrow.down.circle", description: Text(hint))
            }
        }
        .navigationTitle("Downloads")
        // counted again after everything that arrives, and after a file that goes away
        .task(id: waiting + [BookStore.shared.version, VideoStore.shared.version]) { await count() }
    }

    private var waiting: [Int] {
        [EpisodeDownloads.shared.queue.jobs.count, ChapterDownloads.shared.queue.jobs.count, VideoImports.shared.queue.jobs.count]
    }

    private var hint: String {
        let files = "Videos and books of your own are added on the Library screen."
        guard Reading.isEnabled || Watching.isEnabled else { return files }
        return "Chapters, issues and episodes are downloaded from their lists. \(files)"
    }

    /// Manga and comics wait in one queue
    private var chapterUnit: String {
        let units = Set(ChapterDownloads.shared.queue.jobs.map(\.link.site.unit))
        return units.count == 1 ? units.first! : "download"
    }

    private func biggestFirst(_ sizes: [PersistentIdentifier: Int]?) -> [(item: LibraryItem, bytes: Int)] {
        items.compactMap { item in sizes?[item.persistentModelID].map { (item: item, bytes: $0) } }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }

    private func count() async {
        var sizes = Sizes()
        for item in items {
            // a whole season arrives file by file, and every one starts the count again
            guard !Task.isCancelled else { return }
            // the work can leave the library meanwhile
            guard !item.isDeleted, item.modelContext != nil else { continue }
            let id = item.persistentModelID, downloads = item.downloads, ownFiles = item.ownFiles
            if !downloads.isEmpty { sizes.downloads[id] = await DiskSpace.size(of: downloads) }
            if !ownFiles.isEmpty { sizes.ownFiles[id] = await DiskSpace.size(of: ownFiles) }
        }
        if !Task.isCancelled { self.sizes = sizes }
    }

    /// The link, the progress and the marks stay
    private func deleteDownloads(of item: LibraryItem) {
        if let link = item.readingLink { ChapterDownloads.shared.deleteAll(of: link) }
        if let release = item.releaseId { EpisodeDownloads.shared.deleteAll(of: release) }
        sizes?.downloads[item.persistentModelID] = nil
    }
}

private struct SizeRow: View {

    let media: Media
    let bytes: Int

    var body: some View {
        NavigationLink(value: media) {
            HStack {
                MediaRow(media: media)
                Spacer()
                Text(bytes.fileSize)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}

private struct OwnFileRow: View {

    let item: LibraryItem
    let bytes: Int

    @State private var isDeleting = false

    var body: some View {
        SizeRow(media: item.media, bytes: bytes)
            .swipeActions(allowsFullSwipe: false) {
                // the red role would take the row away before the question is answered
                Button("Delete", systemImage: "trash") { isDeleting = true }
                    .tint(.red)
            }
            .fileRemovalDialog(for: item, isPresented: $isDeleting)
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
