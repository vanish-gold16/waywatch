//
//  LibraryRow.swift
//  waywatch
//
//  A work from the library in a list, with what is worth knowing about it at the end
//
import SwiftData
import SwiftUI

struct LibraryRow: View {

    let item: LibraryItem
    /// in the ranking
    var place: Int?

    @Environment(\.modelContext) private var modelContext

    @State private var isRating = false
    @State private var isRemoving = false

    var body: some View {
        NavigationLink(value: item.media) {
            HStack(spacing: Waywatch.Space.x3) {
                if let place {
                    Text(place, format: .number)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 24)
                }
                MediaRow(media: item.media)
                Spacer()
                accessory
            }
            .monospacedDigit()
        }
        .swipeActions(edge: .leading) {
            Button("Rate", systemImage: "slider.horizontal.3") { isRating = true }
                .tint(.accentColor)
        }
        .swipeActions(edge: .trailing) {
            // the red role would take the row away before the question is answered
            let asks = item.asksBeforeRemoval
            Button("Remove", systemImage: "trash", role: asks ? nil : .destructive) {
                if asks { isRemoving = true } else { modelContext.removeFromLibrary(item.media) }
            }
            .tint(.red)
        }
        .sheet(isPresented: $isRating) {
            RatingSheet(media: item.media, marks: item.marks, finishes: item.status == .planned)
        }
        .removalDialog(for: item, isPresented: $isRemoving)
    }

    @ViewBuilder
    private var accessory: some View {
        if let score = item.score {
            Text(score, format: .score)
                .font(.system(.title2, design: .rounded, weight: .bold))
        } else if item.status != .completed, item.progress > 0 {
            let unit = item.type.unit ?? "unit"
            Text(item.unitCount.map { "\(item.progress) / \($0)" } ?? "\(item.progress)")
                .foregroundStyle(.secondary)
                .accessibilityLabel(item.progress == 1 ? "1 \(unit) finished" : "\(item.progress) \(unit)s finished")
        } else {
            Image(systemName: item.status.icon)
                .foregroundStyle(item.status.color)
                .accessibilityLabel(item.status.title(for: item.type))
        }
    }
}
