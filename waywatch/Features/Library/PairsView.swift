//
//  PairsView.swift
//  waywatch
//
//  Works that seem to be in the library twice. Names are all there is to go by, so nothing is merged by itself
//
import SwiftData
import SwiftUI

struct PairsView: View {

    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    @State private var chosen: Merge?

    var body: some View {
        let pairs = items.pairs
        List(pairs) { pair in
            Section {
                NavigationLink(value: pair.staying.media) { RecordRow(item: pair.staying) }
                NavigationLink(value: pair.leaving.media) { RecordRow(item: pair.leaving) }
                Button("Merge into One…", systemImage: "arrow.triangle.merge") { chosen = pair }
                Button("They Are Different", systemImage: "xmark") { DifferentWorks.shared.add(pair.staying.media, pair.leaving.media) }
            }
        }
        .overlay {
            if pairs.isEmpty { ContentUnavailableView("Nothing is here twice", systemImage: "checkmark.circle") }
        }
        .navigationTitle("Here Twice")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $chosen) { pair in MergeSheet(pair: pair) { _ in } }
    }
}
