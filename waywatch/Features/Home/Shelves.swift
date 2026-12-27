//
//  Shelves.swift
//  waywatch
//
//  Horizontal rows of covers on the home screen
//
import SwiftUI

/// Works from the library; hidden when there are none
struct LibraryShelf: View {

    let title: String
    let items: [LibraryItem]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Waywatch.Space.x2) {
                Text(title)
                    .font(.title2.bold())
                    .padding(.horizontal, Waywatch.Space.x4)
                CoverRow(media: items.map(\.media))
            }
        }
    }
}

/// First page of a list from a source; the header opens the whole list
struct CatalogShelf: View {

    let list: CatalogList
    let type: MediaType
    let refresh: Int

    @State private var media: [Media] = []
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x2) {
            let destination = CatalogDestination(list: list, type: type)
            NavigationLink(value: destination) {
                HStack(spacing: Waywatch.Space.x1) {
                    Text(destination.title)
                        .font(.title2.bold())
                    Image(systemName: "chevron.right")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Waywatch.Space.x4)

            if !media.isEmpty {
                CoverRow(media: media)
            } else if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Waywatch.Space.x4)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: CoverRow.coverHeight)
            }
        }
        .task(id: refresh) { await load() }
    }

    private func load() async {
        do {
            media = try await Catalog.list(list, type: type, refresh: refresh > 0)
            failure = nil
        } catch {
            // a shelf that already has something to show keeps it
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

private struct CoverRow: View {

    static let coverHeight: CGFloat = 165

    let media: [Media]

    @State private var position = ScrollPosition(edge: .leading)

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Waywatch.Space.x3) {
                ForEach(media) { media in
                    NavigationLink(value: media) { cover(for: media) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Waywatch.Space.x4)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        // a work picked at the far end goes to the front once it has been read, and has to be seen there
        .onChange(of: media.first?.id) { position.scrollTo(edge: .leading) }
    }

    private func cover(for media: Media) -> some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            PosterView(media: media, height: Self.coverHeight, cornerRadius: Waywatch.Radius.md)
            Text(media.name)
                .font(.subheadline)
                .lineLimit(1)
            // a publisher tells less about a comic than the year
            Text((media.type == .comic ? nil : media.creator) ?? media.year.map(String.init) ?? media.type.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: Self.coverHeight * media.type.posterAspect)
    }
}

extension MediaType {
    /// Apple only publishes the most played albums, and Comic Vine has no ratings
    var hasTopRated: Bool { self != .album && self != .comic }
}
