//
//  RatingSheet.swift
//  waywatch
//
//  Five marks that make the score, see `ScoreCard`
//
import SwiftData
import SwiftUI

struct RatingSheet: View {

    let media: Media
    /// empty when the work hasn't been rated yet
    let savedMarks: [Int]
    /// The score is about to finish the work, so the day is asked for as well
    let finishes: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var marks: [Int]
    @State private var finishedAt: Date? = .now

    init(media: Media, marks: [Int], finishes: Bool = false) {
        self.media = media
        self.savedMarks = marks
        self.finishes = finishes
        let count = media.type.scoreCard.criteria.count
        _marks = State(initialValue: marks.count == count ? marks : Array(repeating: 5, count: count))
    }

    private var card: ScoreCard { media.type.scoreCard }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Array(card.craft.enumerated()), id: \.element) { index, criterion in
                        MarkSlider(criterion: criterion, mark: $marks[index])
                    }
                } header: {
                    Text("Craft")
                } footer: {
                    Text("These four give up to 60 points.")
                }
                Section {
                    MarkSlider(criterion: card.impression, mark: $marks[ScoreCard.craftCount])
                } header: {
                    Text("Impression")
                } footer: {
                    Text("Multiplies the craft by \(ScoreCard.multiplier(for: marks[ScoreCard.craftCount]), format: .multiplier).")
                }
                if finishes {
                    DateRow(title: "Finished", date: $finishedAt)
                }
                if !savedMarks.isEmpty {
                    Button("Remove Score", role: .destructive) {
                        modelContext.setMarks([], of: media)
                        dismiss()
                    }
                }
            }
            // stays in sight while the marks below are moved
            .safeAreaBar(edge: .top) {
                ScoreHeadline(score: ScoreCard.total(of: marks) ?? 0)
                    .animation(.snappy, value: marks)
                    .padding(.horizontal, Waywatch.Space.x6)
                    .padding(.vertical, Waywatch.Space.x2)
            }
            .navigationTitle(media.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        if finishes { modelContext.complete(media, on: finishedAt) }
                        modelContext.setMarks(marks, of: media)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct MarkSlider: View {

    let criterion: ScoreCard.Criterion
    @Binding var mark: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            HStack {
                Text(criterion.title)
                    .font(.headline)
                Spacer()
                Text(mark, format: .number)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.tint)
            }
            Text(criterion.hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Slider(value: value, in: Double(ScoreCard.markRange.lowerBound)...Double(ScoreCard.markRange.upperBound), step: 1) {
                Text(criterion.title)
            }
        }
        .sensoryFeedback(.selection, trigger: mark)
    }

    private var value: Binding<Double> {
        Binding { Double(mark) } set: { mark = Int($0) }
    }
}

#Preview {
    RatingSheet(media: Media.samples[3], marks: [])
        .modelContainer(for: LibraryItem.self, inMemory: true)
}
