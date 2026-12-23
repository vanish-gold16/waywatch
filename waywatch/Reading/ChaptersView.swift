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

    var body: some View {
        List {
            if let failure {
                // the saved list stays below, so this is only a remark
                Label(failure, systemImage: "wifi.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let chapters {
                let read = Set(item.readChapters)
                ForEach(chapters.reversed()) { chapter in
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
                Button("Unlink from MangaLib", systemImage: "personalhotspot.slash", role: .destructive) {
                    modelContext.link(item, to: nil)
                    dismiss()
                }
            }
        }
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

    private func subtitle(of chapter: Chapter) -> String {
        if chapter.isLocked, let date = chapter.opensAt {
            // the site doesn't always say when
            return date == .distantFuture ? "Paid on the site" : "Opens \(date.formatted(.dateTime.day().month().locale(.interface)))"
        }
        return ["Volume \(chapter.volume)", chapter.name, chapter.team].compactMap(\.self).joined(separator: " · ")
    }

    private func load() async {
        if chapters == nil { chapters = ReadingStore.chapters(of: slug) }
        do {
            let fresh = try await MangaLibClient.shared.chapters(of: slug)
            chapters = fresh
            failure = nil
            try ReadingStore.save(fresh, of: slug)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
