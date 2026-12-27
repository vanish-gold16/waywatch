//
//  TwinSection.swift
//  waywatch
//
//  The same work once more in the library: one record came from the user's file, the other from the catalog.
//  On the screen of either there is a way to make them one
//
import SwiftData
import SwiftUI

struct TwinSection: View {

    let media: Media
    /// nil when the work isn't in the library, and only its file is
    let item: LibraryItem?
    /// The screen shows the sheet, this section goes away with the second record
    @Binding var pair: Merge?
    /// The record has become this work
    let onLink: (Media) -> Void

    @Environment(\.modelContext) private var modelContext
    @Query private var items: [LibraryItem]

    @State private var failure: String?

    var body: some View {
        if let twin {
            Section("Also in Your Library") {
                RecordRow(item: twin)
                Button("It’s the Same \(media.type.title)", systemImage: "arrow.triangle.merge") {
                    if let item { pair = Merge(item, with: twin) } else { link(twin) }
                }
                Button("They Are Different", systemImage: "xmark") { DifferentWorks.shared.add(media, twin.media) }
            }
            .fileFailure($failure)
        }
    }

    private var twin: LibraryItem? {
        guard media.type == .movie || media.type == .anime || media.type == .book else { return nil }
        // see `Merge.isWaiting`
        return items.first { item in
            item.media.resembles(media) && ![item.media.id, media.id].contains { !VideoImports.shared.jobs(of: $0).isEmpty }
        }
    }

    private func link(_ twin: LibraryItem) {
        do {
            try modelContext.link(twin, to: media)
            onLink(media)
        } catch {
            failure = error.localizedDescription
        }
    }
}
