//
//  SessionsView.swift
//  waywatch
//
//  Every sitting with a work, the latest first
//
import SwiftData
import SwiftUI

struct SessionsView: View {

    let item: LibraryItem

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        List {
            if !item.unlogged.isEmpty {
                Section {
                    LabeledContent {
                        Text(item.unlogged.reduce(0) { $0 + $1.seconds }.timeSpent)
                    } label: {
                        Text(item.status == .completed ? "Marked as completed" : "Marked by hand")
                        let units = item.unlogged.reduce(0) { $0 + $1.units }
                        if let unit = item.type.unit { Text(units == 1 ? "1 \(unit)" : "\(units) \(unit)s") }
                    }
                } footer: {
                    Text("Counted from the length of the work. Logged time below takes its place.")
                }
            }
            ForEach(sessions) { session in
                LabeledContent {
                    Text(session.seconds.timeSpent)
                } label: {
                    Text(session.date, format: .dateTime.day().month().year().hour().minute().locale(.interface))
                    if let unit = item.type.unit, session.units > 0 {
                        Text(session.units == 1 ? "1 \(unit)" : "\(session.units) \(unit)s")
                    }
                }
            }
            .onDelete { offsets in
                // the list changes with the first deletion, so take all of them out of it beforehand
                offsets.map { sessions[$0] }.forEach(modelContext.deleteSession)
            }
        }
        .monospacedDigit()
        .overlay {
            if sessions.isEmpty, item.unlogged.isEmpty { ContentUnavailableView("No time logged", systemImage: "clock") }
        }
        .navigationTitle("Time Spent")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var sessions: [Session] {
        (item.sessions ?? []).sorted { $0.date > $1.date }
    }
}
