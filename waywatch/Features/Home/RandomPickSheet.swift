//
//  RandomPickSheet.swift
//  waywatch
//
//  Chooses for the user, out of their plans or out of what is popular
//
import SwiftData
import SwiftUI

struct RandomPickSheet: View {

    /// nil picks among all types
    @State var type: MediaType?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [LibraryItem]

    @State private var pool: Pool = .plans
    @State private var pick: Media?
    @State private var isLoading = false
    @State private var failure: String?

    private enum Pool: String, CaseIterable {
        case plans = "My Plans"
        case popular = "Popular"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Waywatch.Space.x4) {
                Picker("Pick from", selection: $pool) {
                    ForEach(Pool.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)

                Group {
                    if isLoading {
                        ProgressView()
                    } else if let pick {
                        card(for: pick)
                    } else {
                        nothingToPick
                    }
                }
                .frame(maxHeight: .infinity)

                Button {
                    Task { await roll() }
                } label: {
                    Label("Roll Again", systemImage: "dice")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(isLoading || pick == nil)
            }
            .padding(Waywatch.Space.x4)
            .navigationTitle("Surprise Me")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Media.self) { MediaDetailView(media: $0) }
            .opensPeople()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Picker("Type", selection: $type) {
                        Text("Any Type").tag(MediaType?.none)
                        ForEach(MediaType.allCases) { Text($0.pluralTitle).tag(MediaType?.some($0)) }
                    }
                }
            }
        }
        .task {
            // with no plans there is nothing to roll, so start from what is popular
            if plans.isEmpty { pool = .popular }
            await roll()
        }
        .onChange(of: pool) { reroll() }
        .onChange(of: type) { reroll() }
        .sensoryFeedback(.impact, trigger: pick)
    }

    private func card(for pick: Media) -> some View {
        NavigationLink(value: pick) {
            VStack(spacing: Waywatch.Space.x3) {
                PosterView(media: pick, height: 300, cornerRadius: Waywatch.Radius.md)
                    .shadow(radius: 12, y: 6)
                Text(pick.name)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                MediaMeta(media: pick)
            }
        }
        .buttonStyle(.plain)
        .id(pick.id)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private var nothingToPick: some View {
        ContentUnavailableView(
            pool == .plans ? "No plans yet" : "Nothing to pick from", systemImage: "dice",
            description: Text(failure ?? "Add something as Planned, or pick from what is popular.")
        )
    }

    // MARK: - Rolling

    private var plans: [Media] {
        items.filter { $0.status == .planned && (type == nil || $0.type == type) }.map(\.media)
    }

    private func reroll() {
        pick = nil
        Task { await roll() }
    }

    private func roll() async {
        failure = nil
        var candidates: [Media] = []
        switch pool {
        case .plans:
            candidates = plans
        case .popular:
            isLoading = true
            defer { isLoading = false }
            do {
                candidates = try await Catalog.list(.popular, type: type ?? Self.typesWithData.randomElement()!)
            } catch {
                failure = error.localizedDescription
            }
            // what is already in the library is not a surprise
            let saved = items.byMediaId
            candidates.removeAll { saved[$0.id] != nil }
        }
        // the same work twice in a row looks like a broken button
        if candidates.count > 1 { candidates.removeAll { $0.id == pick?.id } }
        withAnimation(.snappy) { pick = candidates.randomElement() }
    }

    /// Games and comics need keys, see `Secrets.swift`
    private static var typesWithData: [MediaType] {
        MediaType.allCases.filter { type in
            switch type {
            case .game: !Secrets.igdbClientID.isEmpty
            case .comic: !Secrets.comicVineKey.isEmpty
            default: true
            }
        }
    }
}

#Preview {
    RandomPickSheet(type: nil)
        .modelContainer(for: LibraryItem.self, inMemory: true)
}
