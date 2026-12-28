//
//  PersonView.swift
//  waywatch
//
//  A person and everything they have made or played in, the best known first
//
import SwiftData
import SwiftUI

struct PersonView: View {

    let person: Person

    @Query private var items: [LibraryItem]

    @State private var profile: PersonProfile?
    @State private var failure: String?
    /// nil until the user picks another shelf than the first
    @State private var picked: MediaType?
    @State private var isExpanded = false
    @State private var visit = UUID()

    var body: some View {
        List {
            header
            if let profile {
                if let overview = profile.overview.nonEmpty { about(overview) }
                works(in: profile.shelves)
            } else if let failure {
                Section {
                    Button("\(failure) Try again", systemImage: "arrow.clockwise") {
                        Task { await load() }
                    }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
            if let page = person.url {
                Section {
                    Link(destination: page) { Label("Open in \(person.source.title)", systemImage: "arrow.up.right") }
                }
            }
        }
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        // the name is already in the header; the title stays for the back button's menu
        .toolbar(removing: .title)
        .task { await load() }
    }

    private func load() async {
        // coming back from a work starts the task again
        guard profile == nil else { return }
        failure = nil
        do {
            profile = try await Catalog.profile(of: person)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: Waywatch.Space.x3) {
            PortraitView(person: portrait, size: 140)
            VStack(spacing: Waywatch.Space.x1) {
                Text(person.name)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                // keeps its place while the profile is on the way
                Text(facts ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    /// The profile knows a larger photo
    private var portrait: Person {
        var person = person
        person.photo = profile?.photo ?? person.photo
        return person
    }

    /// "Acting · Born 1963", "Mangaka · 1966–2021" or "Founded 2002"
    private var facts: String? {
        guard let profile else { return nil }
        let years: String? = switch (profile.born, profile.died) {
        case (let born?, let died?): "\(born)–\(died)"
        case (let born?, nil): "\(person.isStudio ? "Founded" : "Born") \(born)"
        case (nil, let died?): "Died \(died)"
        case (nil, nil): nil
        }
        return [profile.occupation, years].compactMap(\.self).joined(separator: " · ").nonEmpty
    }

    private func about(_ overview: String) -> some View {
        Section("About") {
            // a biography can be longer than the list of works under it
            let isLong = overview.count > 300
            Text(overview)
                .lineLimit(isLong && !isExpanded ? 5 : nil)
            if isLong {
                Button(isExpanded ? "Show Less" : "Show More") { withAnimation { isExpanded.toggle() } }
            }
        }
    }

    @ViewBuilder
    private func works(in shelves: [PersonProfile.Shelf]) -> some View {
        if let shelf = shelves.first(where: { $0.type == picked }) ?? shelves.first {
            let saved = items.byMediaId
            Section {
                if shelves.count > 1 {
                    Picker("Type", selection: Binding { shelf.type } set: { picked = $0 }) {
                        ForEach(shelves) { Text("\($0.type.pluralTitle) \($0.works.count)").tag($0.type) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                ForEach(shelf.works) { work in
                    NavigationLink(value: Visit(to: work.media, from: visit)) {
                        HStack {
                            MediaRow(media: shown(work.media), role: work.role)
                            Spacer()
                            AddButton(media: work.media, item: saved[work.id])
                        }
                    }
                }
            } header: {
                Text(shelves.count > 1 ? "Works" : shelf.type.pluralTitle)
            }
        } else {
            Section {
                Text("No other works found")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private extension PersonView {
    /// On the page of an author every book would repeat the name of the author. Two names are worth showing
    func shown(_ media: Media) -> Media {
        var media = media
        if media.creator?.words == person.name.words { media.creator = nil }
        return media
    }
}

#Preview {
    NavigationStack {
        PersonView(person: Person(sourceId: 7467, source: .tmdb, name: "David Fincher"))
            .opensPeople()
    }
    .modelContainer(for: LibraryItem.self, inMemory: true)
}
