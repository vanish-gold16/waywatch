//
//  MediaDetailView.swift
//  waywatch
//
//  Everything about one work. Looks the same whether or not it is in the library
//
import SwiftData
import SwiftUI

struct MediaDetailView: View {

    let media: Media

    @Environment(\.modelContext) private var modelContext
    /// works with this id; there can be several, since every source counts from one
    @Query private var sameId: [LibraryItem]

    @State private var isRating = false
    @State private var overview: String

    init(media: Media) {
        self.media = media
        let sourceId = media.sourceId
        _sameId = Query(filter: #Predicate<LibraryItem> { $0.sourceId == sourceId })
        _overview = State(initialValue: media.overview)
    }

    private var item: LibraryItem? { sameId.first { $0.type == media.type } }

    var body: some View {
        List {
            header
            if let item, let score = item.score {
                scoreSection(score, marks: item.marks)
            }
            if !overview.isEmpty {
                Section("About") { Text(overview) }
            }
            details
        }
        .navigationTitle(media.name)
        .navigationBarTitleDisplayMode(.inline)
        // the name is already in the header; the title stays for the back button's menu
        .toolbar(removing: .title)
        .toolbar {
            if item != nil {
                Menu("More", systemImage: "ellipsis") {
                    Button("Remove from Library", systemImage: "trash", role: .destructive) {
                        modelContext.removeFromLibrary(media)
                    }
                }
            }
        }
        .sheet(isPresented: $isRating) {
            RatingSheet(media: media, marks: item?.marks ?? [])
        }
        .task { await loadOverview() }
    }

    // MARK: - Header

    private var header: some View {
        Section {
            VStack(spacing: Waywatch.Space.x4) {
                PosterView(media: media, height: 260, cornerRadius: Waywatch.Radius.md)
                    .shadow(radius: 12, y: 6)
                VStack(spacing: Waywatch.Space.x1) {
                    Text(media.name)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    MediaMeta(media: media)
                }
                HStack(spacing: Waywatch.Space.x3) {
                    statusButton
                    Button {
                        isRating = true
                    } label: {
                        Label(item?.score == nil ? "Rate" : "Edit Score", systemImage: "slider.horizontal.3")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
                .controlSize(.large)
                // a list draws label icons in the accent color, invisible on an accent button
                .labelStyle(.titleAndIcon)
            }
            .frame(maxWidth: .infinity)
            // the row clips the poster's shadow and the glass without some air around them
            .padding(Waywatch.Space.x3)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    private var statusButton: some View {
        StatusMenu(media: media, status: item?.status) {
            Label(item?.status.title(for: media.type) ?? "Add", systemImage: item?.status.icon ?? "plus")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
    }

    // MARK: - Sections

    private func scoreSection(_ score: Double, marks: [Int]) -> some View {
        Section("My Score") {
            ScoreHeadline(score: score)
            ForEach(Array(zip(media.type.scoreCard.craft, marks)), id: \.0) { criterion, mark in
                LabeledContent(criterion.title, value: mark, format: .number)
            }
            if let impression = marks.last {
                LabeledContent(media.type.scoreCard.impression.title) {
                    Text("\(impression)  ×\(ScoreCard.multiplier(for: impression), format: .multiplier)")
                }
            }
        }
        .monospacedDigit()
    }

    private var details: some View {
        Section("Details") {
            LabeledContent("Type", value: media.type.title)
            if let creator = media.creator { LabeledContent("Artist", value: creator) }
            if let year = media.year { LabeledContent("Year", value: String(year)) }
            if !media.genres.isEmpty {
                LabeledContent("Genres", value: media.genres.joined(separator: ", "))
            }
            if let addedAt = item?.addedAt {
                LabeledContent("Added", value: addedAt.formatted(.dateTime.day().month().year().locale(.interface)))
            }
            Link(destination: media.sourceURL) {
                Label("Open in \(media.type.sourceName)", systemImage: "arrow.up.right")
            }
        }
    }

    private func loadOverview() async {
        guard overview.isEmpty, let loaded = try? await Catalog.overview(of: media), !loaded.isEmpty else { return }
        overview = loaded
        item?.overview = loaded
    }
}

/// "73 of 100, Excellent"
struct ScoreHeadline: View {

    let score: Double

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(score, format: .score)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .contentTransition(.numericText(value: score))
            Text("/ 100")
                .foregroundStyle(.secondary)
            Spacer()
            Text(ScoreCard.verdict(for: score))
                .font(.headline)
                .foregroundStyle(.tint)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
    /// "1.44"
    static var multiplier: Self { .number.precision(.fractionLength(2)).locale(.interface) }
}

#Preview {
    NavigationStack {
        MediaDetailView(media: Media.samples[0])
    }
    .modelContainer(for: LibraryItem.self, inMemory: true)
}
