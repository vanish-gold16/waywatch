//
//  ReleaseSheet.swift
//  waywatch
//
//  Finds a work on AniLibria by hand, when its number on MyAnimeList didn't help
//
import SwiftData
import SwiftUI

struct ReleaseSheet: View {

    let item: LibraryItem

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var text: String
    @State private var query: String
    @State private var releases: [Release]?
    @State private var failure: String?

    init(item: LibraryItem) {
        self.item = item
        _text = State(initialValue: item.name)
        _query = State(initialValue: item.name)
    }

    var body: some View {
        NavigationStack {
            List {
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                } else if let releases {
                    if !releases.isEmpty {
                        // the search of the site is generous and always finds something
                        Text("No certain match. If the title isn't here, AniLibria doesn't have it.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(releases) { release in
                        Button {
                            modelContext.link(item, toRelease: release.id)
                            dismiss()
                        } label: {
                            row(for: release)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .overlay {
                if releases?.isEmpty == true { ContentUnavailableView.search(text: query) }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title")
            .onSubmit(of: .search) { query = text }
            .navigationTitle("Find on AniLibria")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
        }
        .task(id: query) { await search() }
    }

    private func row(for release: Release) -> some View {
        HStack(spacing: Waywatch.Space.x3) {
            AsyncImage(url: release.cover) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color(.secondarySystemFill)
            }
            .frame(width: 56, height: 84)
            .clipShape(.rect(cornerRadius: Waywatch.Radius.sm))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(release.name)
                    .font(.headline)
                    .lineLimit(2)
                if let localName = release.localName {
                    Text(localName)
                        .font(.subheadline)
                        .lineLimit(2)
                }
                Text([release.kind, release.year.map { String($0) }, release.episodeCount.map { "\($0) ep." }]
                    .compactMap(\.self).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func search() async {
        releases = nil
        failure = nil
        do {
            releases = try await AniLibriaClient.shared.search(query)
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}
