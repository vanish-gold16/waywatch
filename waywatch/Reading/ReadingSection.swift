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

    var body: some View {
        Section("Read") {
            if let slug = item.readingSlug {
                NavigationLink {
                    ChaptersView(item: item, slug: slug)
                } label: {
                    Label("Chapters", systemImage: "list.bullet")
                }
            } else {
                Button("Find on MangaLib", systemImage: "magnifyingglass") { isLinking = true }
            }
        }
    }
}
