//
//  ProgressSection.swift
//  waywatch
//
//  How far the user is and how long it took. Only for works in the library
//
import SwiftData
import SwiftUI

struct ProgressSection: View {

    let item: LibraryItem
    /// For a game the big button of the screen is about this
    let offersLog: Bool
    @Binding var isLogging: Bool

    @Environment(\.modelContext) private var modelContext
    @FocusState private var isEditingProgress: Bool

    var body: some View {
        if !isEmpty { section }
    }

    /// A game that has only been started
    private var isEmpty: Bool {
        !offersLog && item.type.unit == nil && quickLogTitle == nil && item.status != .completed && !item.hasSessions && item.secondsSpent == 0
    }

    private var section: some View {
        Section("Progress") {
            if let unit = item.type.unit {
                unitsRow(unit)
            }
            if let title = quickLogTitle {
                Button(title, systemImage: "checkmark.circle") { quickLog() }
            }
            if offersLog { Button("Log Time", systemImage: "clock.badge.checkmark") { isLogging = true } }
            if item.type.unit != nil, item.status != .planned {
                DateRow(title: "Started", date: dates(\.startedAt), range: .distantPast ... (item.finishedAt ?? .now))
            }
            if item.status == .completed {
                DateRow(title: "Finished", date: dates(\.finishedAt), range: Calendar.current.startOfDay(for: item.startedAt ?? .distantPast) ... .now)
            }
            if item.hasSessions || item.secondsSpent > 0 {
                NavigationLink {
                    SessionsView(item: item)
                } label: {
                    LabeledContent("Time Spent", value: item.secondsSpent.timeSpent)
                }
            }
        }
        .monospacedDigit()
    }

    private func unitsRow(_ unit: String) -> some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x2) {
            LabeledContent("\(unit.capitalized)s") {
                HStack(spacing: Waywatch.Space.x1) {
                    TextField("0", value: progress, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .focused($isEditingProgress)
                        .foregroundStyle(.tint)
                        .accessibilityLabel("\(unit.capitalized)s finished")
                        // on the section itself it would be there once for every row
                        .toolbar {
                            // the number pad has no key of its own to close it
                            ToolbarItemGroup(placement: .keyboard) {
                                Spacer()
                                Button("Done") { isEditingProgress = false }
                            }
                        }
                    if let count = item.unitCount { Text("of \(count)") }
                }
            }
            if let count = item.unitCount, count > 0 {
                ProgressView(value: Double(min(item.progress, count)), total: Double(count))
            }
        }
    }

    /// Nothing instead of a zero, which would stay next to what is typed
    private var progress: Binding<Int?> {
        Binding { item.progress.nonZero } set: { modelContext.setProgress($0 ?? 0, of: item) }
    }

    private func dates(_ path: ReferenceWritableKeyPath<LibraryItem, Date?>) -> Binding<Date?> {
        Binding { item[keyPath: path] } set: { date in
            item[keyPath: path] = date
            modelContext.saveNow()
        }
    }

    // MARK: - One tap instead of the sheet

    /// Offered only when the length is known, so that the journal gets a real number
    private var quickLogTitle: String? {
        guard item.unitMinutes != nil, item.status != .completed else { return nil }
        if let unit = item.type.unit { return "Finished \(unit.capitalized) \(item.progress + 1)" }
        return item.type == .album ? "Listened Today" : "Watched Today"
    }

    private func quickLog() {
        guard let minutes = item.unitMinutes else { return }
        let hasUnits = item.type.unit != nil
        modelContext.log(Session(seconds: minutes * 60, units: hasUnits ? 1 : 0), for: item, finishes: !hasUnits)
    }
}
