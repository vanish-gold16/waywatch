//
//  UndatedView.swift
//  waywatch
//
//  Finished works nobody has given a day to, with a place to do it for all of them at once
//
import SwiftData
import SwiftUI

struct UndatedView: View {

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    /// works given a date here: they stay in the list, so that a wrong tap can be corrected
    @State private var changed: Set<PersistentIdentifier> = []

    var body: some View {
        List(items.filter { $0.status == .completed && ($0.finishedAt == nil || changed.contains($0.persistentModelID)) }) { item in
            VStack(alignment: .leading, spacing: Waywatch.Space.x2) {
                MediaRow(media: item.media)
                DateRow(title: "Finished", date: Binding { item.finishedAt } set: { date in
                    changed.insert(item.persistentModelID)
                    item.finishedAt = date
                    modelContext.saveNow()
                })
            }
        }
        .navigationTitle("Without a Date")
        .navigationBarTitleDisplayMode(.inline)
    }
}
