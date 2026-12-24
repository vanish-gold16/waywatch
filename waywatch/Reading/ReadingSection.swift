//
//  ReadingSection.swift
//  waywatch
//
//  The way from the detail screen into the reader
//
import SwiftData
import SwiftUI

struct ReadingSection: View {

    let item: LibraryItem
    let site: ReadingSite
    @Binding var isLinking: Bool
    @Binding var start: ReadingStart?

    @Environment(\.modelContext) private var modelContext

    @State private var chapters: [Chapter] = []
    @State private var isMatching = false
    /// Unlinked a moment ago: the match wasn't right after all, and it would only come back
    @State private var wasLinked = false

    var body: some View {
        Section("Read") {
            if let link = item.readingLink {
                if let next = item.nextChapter(in: chapters) {
                    Button(next.position > 0 ? "Continue \(next.chapter.title)" : "Read \(next.chapter.title)", systemImage: "book") {
                        start = next
                    }
                }
                NavigationLink {
                    ChaptersView(item: item, link: link)
                } label: {
                    Label("\(site.unit.capitalized)s", systemImage: "list.bullet")
                }
                .task(id: link) { await loadChapters(of: link) }
            } else {
                Button {
                    if wasLinked { isLinking = true } else { isMatching = true }
                } label: {
                    HStack {
                        Label("Find on \(site.title)", systemImage: "magnifyingglass")
                        if isMatching {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isMatching)
                .task(id: isMatching) { if isMatching { await match() } }
            }
        }
    }

    /// Without a certain match the user looks through the list
    private func match() async {
        let title = try? await Reading.match(for: item)
        guard !Task.isCancelled else { return }
        isMatching = false
        if let title { modelContext.link(item, to: title.slug) } else { isLinking = true }
    }

    /// The saved list is enough here, `ChaptersView` brings a fresh one
    private func loadChapters(of link: ReadingLink) async {
        wasLinked = true
        if let saved = ReadingStore.chapters(of: link) {
            chapters = saved
        } else if let fresh = try? await link.site.source.chapters(of: link.slug) {
            chapters = fresh
            try? ReadingStore.save(fresh, of: link)
        }
    }
}
