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

    private var downloads: Downloads { .shared }

    var body: some View {
        List {
            if let failure {
                // the saved list stays below, so this is only a remark
                Label(failure, systemImage: "wifi.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let problem = downloads.failure {
                HStack {
                    Label(problem, systemImage: "exclamationmark.arrow.circlepath")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !downloads.queue.isEmpty {
                        Spacer()
                        Button("Try Again") { downloads.start() }
                            .buttonStyle(.borderless)
                    }
                }
            }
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
                Section(size > 0 ? "On This iPhone: \(size.formatted(.byteCount(style: .file).locale(.interface)))" : "Offline") {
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
            Button("Delete", role: .destructive) { downloads.delete(chapters ?? [], of: slug) }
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
        .onChange(of: savedCount, initial: true) { size = savedCount > 0 ? ReadingStore.size(of: slug) : 0 }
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

    @ViewBuilder
    private func downloadButton(for chapter: Chapter) -> some View {
        Group {
            if downloads.isSaved(chapter, of: slug) {
                Menu {
                    Button("Delete Download", systemImage: "trash", role: .destructive) { downloads.delete([chapter], of: slug) }
                } label: {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.tint)
                }
                .accessibilityLabel("Downloaded")
            } else if downloads.isWaiting(chapter) {
                Button { downloads.cancel(chapter) } label: {
                    if downloads.queue.first?.chapter.id == chapter.id {
                        Gauge(value: downloads.progress) {}
                            .gaugeStyle(.accessoryCircularCapacity)
                            .scaleEffect(0.42)
                            .frame(width: 24, height: 24)
                            .tint(.accentColor)
                    } else {
                        Image(systemName: "clock")
                    }
                }
                .accessibilityLabel("Cancel Download")
            } else {
                Button { downloads.add([chapter], of: slug) } label: { Image(systemName: "arrow.down.circle") }
                    .accessibilityLabel("Download")
            }
        }
        .font(.title3)
        .foregroundStyle(.secondary)
        .buttonStyle(.borderless)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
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
