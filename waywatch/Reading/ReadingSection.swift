//
//  ReadingSection.swift
//  waywatch
//
//  The way from the detail screen into the reader
//
import SwiftUI

struct ReadingSection: View {

    let item: LibraryItem
    @Binding var isLinking: Bool
    @Binding var start: ReadingStart?

    @State private var chapters: [Chapter] = []

    var body: some View {
        Section("Read") {
            if let slug = item.readingSlug {
                if let next = item.nextChapter(in: chapters) {
                    Button(next.position > 0 ? "Continue \(next.chapter.title)" : "Read \(next.chapter.title)", systemImage: "book") {
                        start = next
                    }
                }
                NavigationLink {
                    ChaptersView(item: item, slug: slug)
                } label: {
                    Label("Chapters", systemImage: "list.bullet")
                }
                .task(id: slug) { await loadChapters(of: slug) }
            } else {
                Button("Find on MangaLib", systemImage: "magnifyingglass") { isLinking = true }
            }
        }
    }

    /// The saved list is enough here, `ChaptersView` brings a fresh one
    private func loadChapters(of slug: String) async {
        if let saved = ReadingStore.chapters(of: slug) {
            chapters = saved
        } else if let fresh = try? await MangaLibClient.shared.chapters(of: slug) {
            chapters = fresh
            try? ReadingStore.save(fresh, of: slug)
        }
    }
}
