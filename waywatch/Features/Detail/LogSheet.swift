//
//  LogSheet.swift
//  waywatch
//
//  Writes a sitting down by hand: when, how long, how many episodes, chapters or pages
//
import SwiftData
import SwiftUI

struct LogSheet: View {

    let item: LibraryItem

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date.now
    @State private var minutes: Int
    @State private var units: Int
    @State private var isFinished = false
    @FocusState private var isEditingUnits: Bool

    init(item: LibraryItem) {
        self.item = item
        _units = State(initialValue: item.type.unit == nil || item.type == .book ? 0 : 1)
        _minutes = State(initialValue: item.unitMinutes ?? 30)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Time") {
                    HStack(spacing: 0) {
                        wheel("Hours", values: 0..<24, selection: hours) { "\($0) h" }
                        wheel("Minutes", values: 0..<60, selection: minutesOfHour) { "\($0) min" }
                    }
                    .frame(height: 130)
                }
                Section {
                    if item.type == .book {
                        pagesRow
                    } else if let unit = item.type.unit {
                        Stepper(value: $units, in: 0...500) {
                            LabeledContent("\(unit.capitalized)s", value: units, format: .number)
                        }
                    }
                    DatePicker("When", selection: $date, in: ...Date.now)
                    if item.status != .completed {
                        Toggle("Finished It", isOn: $isFinished)
                    }
                }
            }
            .monospacedDigit()
            .navigationTitle("Log Time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        modelContext.log(Session(date: date, seconds: minutes * 60, units: units), for: item, finishes: isFinished)
                        dismiss()
                    }
                    .disabled(minutes == 0 && units == 0)
                }
            }
            .onChange(of: units) { old, new in
                // three episodes take three times longer; a time set by hand only moves by the difference
                guard let length = item.unitMinutes else { return }
                minutes = min(max(0, minutes + (new - old) * length), 24 * 60 - 1)
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// An evening is dozens of pages, too many to step through
    private var pagesRow: some View {
        LabeledContent("Pages") {
            TextField("0", text: pages)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .focused($isEditingUnits)
                .foregroundStyle(.tint)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { isEditingUnits = false }
                    }
                }
        }
    }

    /// Follows every key: a number is handed over only when the field is left, and the check mark doesn't
    /// wait for that. Nothing instead of a zero, which would stay next to what is typed
    private var pages: Binding<String> {
        Binding { units == 0 ? "" : String(units) } set: { units = min(Int($0.filter(\.isNumber)) ?? 0, 9_999) }
    }

    private func wheel(_ title: String, values: Range<Int>, selection: Binding<Int>,
                       label: @escaping (Int) -> String) -> some View {
        Picker(title, selection: selection) {
            ForEach(values, id: \.self) { Text(label($0)) }
        }
        .pickerStyle(.wheel)
    }

    private var hours: Binding<Int> {
        Binding { minutes / 60 } set: { minutes = $0 * 60 + minutes % 60 }
    }

    private var minutesOfHour: Binding<Int> {
        Binding { minutes % 60 } set: { minutes = minutes / 60 * 60 + $0 }
    }
}
