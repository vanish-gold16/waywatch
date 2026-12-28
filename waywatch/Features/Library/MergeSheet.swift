//
//  MergeSheet.swift
//  waywatch
//
//  Two records of one work become one. Almost everything is kept, and where only one of the two can be right,
//  the user says which
//
import SwiftData
import SwiftUI

struct MergeSheet: View {

    let pair: Merge
    /// The work that is left
    let onMerge: (Media) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            MergeForm(pair: pair) { media in
                dismiss()
                onMerge(media)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
        }
    }
}

struct MergeForm: View {

    let pair: Merge
    let onMerge: (Media) -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var choice = Merge.Choice()
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                RecordRow(item: pair.staying)
                RecordRow(item: pair.leaving)
            } footer: {
                Text(outcome)
            }
            if pair.hasTwoScores {
                picker("Your Score", $choice.score) { $0.score?.formatted(.score) }
            }
            if pair.hasTwoFinishes {
                picker("Finished", $choice.finish) { $0.finishedAt?.formatted(.dateTime.day().month().year().locale(.interface)) }
            }
            if pair.hasTwoFiles {
                let count = pair.crowdedPlaces.count
                picker(count > 1 ? "Files of \(count) Episodes" : "File", $choice.files,
                       footer: "The other \(count > 1 ? "ones are" : "one is") deleted, and the app can’t download \(count > 1 ? "them" : "it") again.") {
                    $0.ownFiles.first?.lastPathComponent
                }
            }
        }
        .navigationTitle("Merge into One")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) { merge() }
                    .disabled(!pair.isSettled(by: choice))
            }
        }
        .alert("Can’t Merge", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
        } message: {
            Text(failure ?? "")
        }
    }

    private var outcome: String {
        let isOneName = pair.staying.name == pair.leaving.name
        let kept = "\(isOneName ? pair.staying.media.sourceName.map { "The one from \($0)" } ?? "The first one" : pair.staying.name) stays. The time, the progress, the notes and the files of both come together in it."
        return pair.needsChoice ? "\(kept) Only one of these can stay:" : kept
    }

    private func picker(_ title: String, _ selection: Binding<Merge.Side?>, footer: String = "",
                        value: @escaping (LibraryItem) -> String?) -> some View {
        Section {
            Picker(title, selection: selection) {
                ForEach([Merge.Side.staying, .leaving], id: \.self) { side in
                    VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                        Text(value(pair.item(on: side)) ?? "")
                        Text(pair.name(of: side))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .tag(Merge.Side?.some(side))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }

    private func merge() {
        do {
            let media = pair.staying.media
            try modelContext.merge(pair, choice: choice)
            onMerge(media)
        } catch {
            failure = error.localizedDescription
        }
    }
}

private extension Merge {
    /// The two are mostly called the same, and then they are told apart by where they come from
    func name(of side: Side) -> String {
        let item = item(on: side), other = self.item(on: side == .leaving ? .staying : .leaving)
        guard item.name == other.name else { return item.name }
        let source = item.media.sourceName ?? "From your file"
        guard item.media.sourceName == other.media.sourceName else { return source }
        return "Added \(item.addedAt.formatted(.dateTime.day().month().hour().minute().locale(.interface)))"
    }
}

/// A work with what the user has done with it
struct RecordRow: View {

    let item: LibraryItem

    var body: some View {
        HStack(spacing: Waywatch.Space.x3) {
            PosterView(media: item.media, height: item.type.posterAspect == 1 ? 56 : 84)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(item.name)
                    .font(.headline)
                    .lineLimit(2)
                Text([item.type.title, item.media.sourceName ?? "From your file"].joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(facts.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Completed · 73 / 100 · 2h 5m · 1 file"
    private var facts: [String] {
        let seconds = item.logged.reduce(0) { $0 + $1.seconds }
        let files = item.ownFiles.count
        return [item.status.title(for: item.type), item.score.map { "\($0.formatted(.score)) / 100" }, seconds > 0 ? seconds.timeSpent : nil,
                files > 0 ? "\(files) file\(files == 1 ? "" : "s")" : nil].compactMap(\.self)
    }
}
