//
//  PeopleSection.swift
//  waywatch
//
//  Who made a work and who plays in it. Everyone opens the screen with the rest of their works
//
import SwiftUI

struct PeopleSection: View {

    let type: MediaType
    let credits: [Credit]
    /// The source is taking its time
    let isLoading: Bool
    /// Why nobody is here. Silence would look as if the source knew nobody
    let failure: String?
    let onRetry: () -> Void

    @State private var visit = UUID()
    /// Grows with the text, so that a surname still fits
    @ScaledMetric(relativeTo: .caption) private var columnWidth: CGFloat = 92

    var body: some View {
        if !credits.isEmpty {
            Section(title) {
                if credits.count <= Self.rowLimit {
                    ForEach(credits) { credit in
                        NavigationLink(value: Visit(to: credit.person, from: visit)) { row(for: credit) }
                    }
                } else {
                    shelf
                }
            }
        } else if let failure {
            Section(title) {
                Button("\(failure) Try again", systemImage: "arrow.clockwise", action: onRetry)
            }
        } else if isLoading {
            Section(title) {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var title: String {
        switch type {
        case .movie, .show, .anime: "Cast & Crew"
        case .manga, .comic: "Created By"
        case .game: credits.count > 1 ? "Developers" : "Developer"
        case .album: credits.count > 1 ? "Artists" : "Artist"
        case .book: credits.count > 1 ? "Authors" : "Author"
        }
    }

    /// A manga or a book has one or two authors, and a shelf would be almost empty
    private static let rowLimit = 3
    private static let portraitSize: CGFloat = 76

    private func row(for credit: Credit) -> some View {
        HStack(spacing: Waywatch.Space.x3) {
            PortraitView(person: credit.person, size: 48)
            VStack(alignment: .leading) {
                Text(credit.person.name)
                if let role = credit.role {
                    Text(role)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var shelf: some View {
        ScrollView(.horizontal) {
            // a lazy one takes its height from those on the screen, and would cut off longer roles further on
            HStack(alignment: .top, spacing: Waywatch.Space.x3) {
                ForEach(credits) { credit in
                    NavigationLink(value: Visit(to: credit.person, from: visit)) {
                        VStack(spacing: Waywatch.Space.x1) {
                            PortraitView(person: credit.person, size: Self.portraitSize)
                            Text(credit.person.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(2)
                            if let role = credit.role {
                                Text(role)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .frame(width: columnWidth)
                        .contentShape(.rect)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Waywatch.Space.x4)
            .padding(.vertical, Waywatch.Space.x3)
        }
        .scrollIndicators(.hidden)
        .listRowInsets(EdgeInsets())
    }
}

/// A step from a work to its person or from a person to a work. People walk in circles here, from a manga to
/// its author and to the same manga, and a list shows a row as picked when its value is already on the way.
/// So the steps from every screen are its own
struct Visit<Place: Hashable>: Hashable {
    let place: Place
    let screen: UUID

    init(to place: Place, from screen: UUID) {
        self.place = place
        self.screen = screen
    }
}

extension View {
    /// Every stack that shows works needs it: a work leads to its people, and a person to other works
    func opensPeople() -> some View {
        navigationDestination(for: Visit<Person>.self) { PersonView(person: $0.place) }
            .navigationDestination(for: Visit<Media>.self) { MediaDetailView(media: $0.place) }
    }
}
