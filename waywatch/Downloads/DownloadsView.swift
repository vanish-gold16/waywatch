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
        let visible = items.compactMap { item in sizes?[item.persistentModelID].map { (item: item, bytes: $0) } }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
        let books = visible.filter { $0.item.type == .book }

        List {
            QueueRow(queue: EpisodeDownloads.shared.queue, unit: "episode")
            QueueRow(queue: ChapterDownloads.shared.queue, unit: chapterUnit)
            ForEach(visible.filter { $0.item.type != .book }, id: \.item) { item, bytes in
                SizeRow(media: item.media, bytes: bytes)
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash", role: .destructive) { deleteDownloads(of: item) }
                    }
            }
            if !books.isEmpty {
                Section {
                    ForEach(books, id: \.item) { BookFileRow(item: $0.item, bytes: $0.bytes) }
                } header: {
                    Text("Your Files")
                } footer: {
                    Text("Books you have added yourself. The app can’t download them again, so the backup of the phone keeps them too.")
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
            } else if visible.isEmpty, EpisodeDownloads.shared.queue.jobs.isEmpty, ChapterDownloads.shared.queue.jobs.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "arrow.down.circle", description: Text(hint))
            }
        }
        .navigationTitle("Downloads")
        // counted again after everything that arrives, and after a book that goes away
        .task(id: [EpisodeDownloads.shared.queue.jobs.count, ChapterDownloads.shared.queue.jobs.count, BookStore.shared.version]) {
            await count()
        }
    }

    private var hint: String {
        let books = "Books of your own are added on the Library screen."
        guard Reading.isEnabled || Watching.isEnabled else { return books }
        return "Chapters, issues and episodes are downloaded from their lists. \(books)"
    }

    /// Manga and comics wait in one queue
    private var chapterUnit: String {
        let units = Set(ChapterDownloads.shared.queue.jobs.map(\.link.site.unit))
        return units.count == 1 ? units.first! : "download"
    }

    private func count() async {
        var sizes: [PersistentIdentifier: Int] = [:]
        for item in items {
            let places = item.files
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

private struct BookFileRow: View {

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
