//
//  ChaptersView.swift
//  waywatch
//
//  Chapters or issues of a linked work, the newest first
//
import SwiftData
import SwiftUI

struct ChaptersView: View {

    let item: LibraryItem
    let link: ReadingLink

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var chapters: [Chapter]?
    @State private var failure: String?
    @State private var start: ReadingStart?
    @State private var noting: Chapter?
    @State private var commenting: CommentPlace?
    /// The note to open once the sheet is gone
    @State private var wanted: Note?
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
                if let whole, !chapters.isEmpty, chapters.count < whole {
                    // better to know it before the first one
                    Text("\(link.site.title) has \(chapters.count) of \(whole) \(unit)s.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                let read = Set(item.readChapters), notes = item.notes(among: chapters)
                ForEach(chapters.reversed()) { chapter in
                    HStack {
                        Button {
                            // a chapter left in the middle opens where it was left
                            let position = chapter.id == item.openChapter && !read.contains(chapter.id) ? item.openPosition : 0
                            start = ReadingStart(chapters: chapters, chapter: chapter, position: position)
                        } label: {
                            row(for: chapter, isRead: read.contains(chapter.id), hasNotes: notes[chapter.id] != nil)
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
                ContentUnavailableView("No \(unit)s", systemImage: "book.closed",
                                       description: Text("The site has this title, but nothing to read in it."))
            }
        }
        .navigationTitle("\(unit.capitalized)s")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("More", systemImage: "ellipsis") {
                let next = nextToDownload
                Section(size > 0 ? "On This iPhone: \(size.fileSize)" : "Offline") {
                    ForEach([5, 20], id: \.self) { count in
                        Button("Download Next \(count)", systemImage: "arrow.down.circle") {
                            downloads.add(next.prefix(count), of: link)
                        }
                        .disabled(next.isEmpty)
                    }
                    Button("Delete Read \(unit.capitalized)s", systemImage: "checkmark.circle") {
                        let read = Set(item.readChapters)
                        downloads.delete((chapters ?? []).filter { read.contains($0.id) }, of: link)
                    }
                    Button("Delete All Downloads", systemImage: "trash", role: .destructive) { isDeleting = true }
                }
                Button("Unlink from \(link.site.title)", systemImage: "personalhotspot.slash", role: .destructive) { isUnlinking = true }
            }
        }
        .confirmationDialog("Delete all downloaded \(unit)s?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { downloads.deleteAll(of: link) }
        } message: {
            Text("They can be downloaded again while the site has them.")
        }
        .confirmationDialog("Unlink from \(link.site.title)?", isPresented: $isUnlinking, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                modelContext.link(item, to: nil)
                dismiss()
            }
        } message: {
            Text("Downloaded \(unit)s and the marks on read ones are deleted. The progress and the time stay.")
        }
        .task(id: savedCount) { size = await DiskSpace.size(of: item.downloads) }
        .sheet(item: $noting) {
            if let note = wanted, let chapters { start = item.reading(note, in: chapters) }
            wanted = nil
        } content: { chapter in
            NoteSheet(item: item, place: NotePlace(chapter), notes: item.notes(among: chapters ?? [])[chapter.id] ?? []) { wanted = $0 }
        }
        .sheet(item: $commenting) { CommentsSheet(item: item, place: $0) }
        .fullScreenCover(item: $start) { ReaderView(item: item, link: link, start: $0) }
        .refreshable { await load() }
        .task { await load() }
    }

    private var unit: String { link.site.unit }

    /// The catalog counts comics by issues like the site does. For manga the two counts have little
    /// in common: translators split chapters and add extras
    private var whole: Int? { item.type == .comic ? item.unitCount ?? item.releasedCount : nil }

    private func row(for chapter: Chapter, isRead: Bool, hasNotes: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(chapter.title)
                    .font(.headline)
                    .foregroundStyle(isRead || chapter.isLocked ? .secondary : .primary)
                if let subtitle = subtitle(of: chapter) {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if hasNotes { NoteMark() }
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
                    modelContext.setRead(!isRead, [chapter], in: chapters ?? [], of: item)
                }
                Button("Mark Everything up to Here as Read", systemImage: "checkmark.circle.badge.questionmark") {
                    let before = (chapters ?? []).prefix { $0.id != chapter.id }
                    modelContext.setRead(true, before + [chapter], in: chapters ?? [], of: item)
                }
            }
            Button("Notes…", systemImage: "note.text") { noting = chapter }
            CommentsButton(type: item.type, title: "Comments…") { commenting = .chapter(chapter, page: nil) }
        }
    }

    private func downloadButton(for chapter: Chapter) -> some View {
        DownloadButton(status: downloads.status(of: chapter, of: link)) {
            downloads.add([chapter], of: link)
        } cancel: {
            downloads.cancel(chapter)
        } delete: {
            downloads.delete([chapter], of: link)
        }
    }

    private var savedCount: Int { (chapters ?? []).count { downloads.isSaved($0, of: link) } }

    /// Unread chapters after the place where the user is, without those already here or on the way
    private var nextToDownload: [Chapter] {
        guard let chapters, let first = item.nextChapter(in: chapters)?.chapter,
              let place = chapters.firstIndex(of: first) else { return [] }
        let read = Set(item.readChapters)
        return chapters[place...].filter {
            !$0.isLocked && !read.contains($0.id) && !downloads.isSaved($0, of: link) && !downloads.isWaiting($0)
        }
    }

    private func subtitle(of chapter: Chapter) -> String? {
        if chapter.isLocked, let date = chapter.opensAt {
            // the site doesn't always say when
            return date == .distantFuture ? "Paid on the site" : "Opens \(date.formatted(.dateTime.day().month().locale(.interface)))"
        }
        // an issue without a number already has its name for a title
        let name = chapter.name == chapter.title ? nil : chapter.name
        return [chapter.volume.map { "Volume \($0)" }, name, chapter.team].compactMap(\.self).joined(separator: " · ").nonEmpty
    }

    private func load() async {
        if chapters == nil { chapters = ReadingStore.chapters(of: link) }
        downloads.refresh(link)
        do {
            let fresh = try await link.site.source.chapters(of: link.slug)
            let merged = ReadingStore.merge(fresh, keeping: chapters ?? [], saved: ReadingStore.savedChapters(of: link))
            chapters = merged
            failure = nil
            try ReadingStore.save(merged, of: link)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
