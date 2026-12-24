//
//  DateRow.swift
//  waywatch
//
//  A day that can be missing: nobody remembers when they saw everything
//
import SwiftUI

struct DateRow: View {

    let title: String
    @Binding var date: Date?
    var range: ClosedRange<Date> = .distantPast ... .now

    var body: some View {
        HStack(spacing: Waywatch.Space.x3) {
            if let date {
                DatePicker(title, selection: Binding { date } set: { self.date = $0 }, in: range, displayedComponents: .date)
                Button("Clear", systemImage: "xmark.circle.fill") { self.date = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear \(title)")
            } else {
                LabeledContent(title) {
                    Button("Add Date") { date = min(.now, range.upperBound) }
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}
