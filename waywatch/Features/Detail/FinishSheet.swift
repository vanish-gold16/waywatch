//
//  FinishSheet.swift
//  waywatch
//
//  For a work finished some other day: when it was, or that nobody remembers
//
import SwiftData
import SwiftUI

struct FinishSheet: View {

    let media: Media

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Finished", selection: $date, in: ...Date.now, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
                Section {
                    Button("I Don't Remember") { save(nil) }
                } footer: {
                    Text("Without a date it counts only in the statistics of all time.")
                }
            }
            .navigationTitle(media.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { save(date) }
                }
            }
        }
    }

    private func save(_ date: Date?) {
        modelContext.complete(media, on: date)
        dismiss()
    }
}
