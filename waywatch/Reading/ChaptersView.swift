//
//  ChaptersView.swift
//  waywatch
//
//  Chapters of a linked work, the newest first
//
import SwiftData
import SwiftUI

struct ChaptersView: View {

    let item: LibraryItem
    let slug: String

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var chapters: [Chapter]?
    @State private var failure: String?
    @State private var start: ReadingStart?
    @State private var size = 0
    @State private var isDeleting = false
    @State private var isUnlinking = false

    private var downloads: ChapterDownloads { .shared }

    var body: some View {
        List {
            if let failure {
                // the saved list stays below, so this is only a remark
                Label(failure, systemImage: "wifi.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            DownloadFailure(queue: downloads.queue)
            if let chapters {
                let read = Set(item.readChapters)
                ForEach(chapters.reversed()) { chapter in
                    HStack {
                        Button {
                            // a chapter left in the middle opens where it was left
                            let position = chapter.id == item.openChapter && !read.contains(chapter.id) ? item.openPosition : 0
                            start = ReadingStart(chapters: chapters, chapter: chapter, position: position)
                        } label: {
                            row(for: chapter, isRead: read.contains(chapter.id))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(chapter.isLocked)
                        if !chapter.isLocked { downloadButton(for: chapter) }
                    }
                }
            } else if failure == nil {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .listStyle(.plain)
        .overlay {
            if chapters?.isEmpty == true {
                ContentUnavailableView("No chapters", systemImage: "book.closed",
                                       description: Text("The site has this title, but nothing to read in it."))
            }
        }
        .navigationTitle("Chapters")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("More", systemImage: "ellipsis") {
                let next = nextToDownload
                Section(size > 0 ? "On This iPhone: \(size.fileSize)" : "Offline") {
                    ForEach([5, 20], id: \.self) { count in
                        Button("Download Next \(count)", systemImage: "arrow.down.circle") {
                            downloads.add(next.prefix(count), of: slug)
                        }
                        .disabled(next.isEmpty)
                    }
                    Button("Delete Read Chapters", systemImage: "checkmark.circle") {
                        let read = Set(item.readChapters)
                        downloads.delete((chapters ?? []).filter { read.contains($0.id) }, of: slug)
                    }
                    Button("Delete All Downloads", systemImage: "trash", role: .destructive) { isDeleting = true }
                }
                Button("Unlink from MangaLib", systemImage: "personalhotspot.slash", role: .destructive) { isUnlinking = true }
            }
        }
        .confirmationDialog("Delete all downloaded chapters?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { downloads.deleteAll(of: slug) }
        } message: {
            Text("They can be downloaded again while the site has them.")
        }
        .confirmationDialog("Unlink from MangaLib?", isPresented: $isUnlinking, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                modelContext.link(item, to: nil)
                dismiss()
            }
        } message: {
            Text("Downloaded chapters and the marks on read ones are deleted. The progress and the time stay.")
        }
        .task(id: savedCount) { size = await DiskSpace.size(of: item.downloads) }
        .fullScreenCover(item: $start) { ReaderView(item: item, slug: slug, start: $0) }
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(for chapter: Chapter, isRead: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(chapter.title)
                    .font(.headline)
                    .foregroundStyle(isRead || chapter.isLocked ? .secondary : .primary)
                Text(subtitle(of: chapter))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if chapter.isLocked {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Not open yet")
            } else if isRead {
                Image(systemName: "checkmark")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Read")
            }
        }
        .contextMenu {
            if !chapter.isLocked {
                Button(isRead ? "Mark as Unread" : "Mark as Read", systemImage: isRead ? "circle" : "checkmark.circle") {
                    modelContext.setRead(!isRead, [chapter], of: item)
                }
                Button("Mark Everything up to Here as Read", systemImage: "checkmark.circle.badge.questionmark") {
                    let before = (chapters ?? []).prefix { $0.id != chapter.id }
                    modelContext.setRead(true, before + [chapter], of: item)
                }
            }
        }
    }

    private func downloadButton(for chapter: Chapter) -> some View {
        DownloadButton(status: downloads.status(of: chapter, of: slug)) {
            downloads.add([chapter], of: slug)
        } cancel: {
            downloads.cancel(chapter)
        } delete: {
            downloads.delete([chapter], of: slug)
        }
    }

    private var savedCount: Int { (chapters ?? []).count { downloads.isSaved($0, of: slug) } }

    /// Unread chapters after the place where the user is, without those already here or on the way
    private var nextToDownload: [Chapter] {
        guard let chapters, let first = item.nextChapter(in: chapters)?.chapter,
              let place = chapters.firstIndex(of: first) else { return [] }
        let read = Set(item.readChapters)
        return chapters[place...].filter {
            !$0.isLocked && !read.contains($0.id) && !downloads.isSaved($0, of: slug) && !downloads.isWaiting($0)
        }
    }

    private func subtitle(of chapter: Chapter) -> String {
        if chapter.isLocked, let date = chapter.opensAt {
            // the site doesn't always say when
            return date == .distantFuture ? "Paid on the site" : "Opens \(date.formatted(.dateTime.day().month().locale(.interface)))"
        }
        return ["Volume \(chapter.volume)", chapter.name, chapter.team].compactMap(\.self).joined(separator: " · ")
    }

    private func load() async {
        if chapters == nil { chapters = ReadingStore.chapters(of: slug) }
        downloads.refresh(slug)
        do {
            let fresh = try await MangaLibClient.shared.chapters(of: slug)
            let merged = ReadingStore.merge(fresh, keeping: chapters ?? [], saved: ReadingStore.savedChapters(of: slug))
            chapters = merged
            failure = nil
            try ReadingStore.save(merged, of: slug)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
