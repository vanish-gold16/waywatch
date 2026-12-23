//
//  LinkSheet.swift
//  waywatch
//
//  Finds a work from the library on the site. The user confirms the match:
//  fan comics often carry the very same name
//
import SwiftData
import SwiftUI

struct LinkSheet: View {

    let item: LibraryItem

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var text: String
    @State private var query: String
    @State private var titles: [SiteTitle]?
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
                } else if let titles {
                    ForEach(titles) { title in
                        Button {
                            modelContext.link(item, to: title.slug)
                            dismiss()
                        } label: {
                            row(for: title)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
            .listStyle(.plain)
            .overlay {
                if titles?.isEmpty == true { ContentUnavailableView.search(text: query) }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title")
            .onSubmit(of: .search) { query = text }
            .navigationTitle("Find on MangaLib")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
        }
        .task(id: query) { await search() }
    }

    private func row(for title: SiteTitle) -> some View {
        HStack(spacing: Waywatch.Space.x3) {
            SiteCover(url: title.cover)
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(title.name)
                    .font(.headline)
                    .lineLimit(2)
                if let localName = title.localName {
                    Text(localName)
                        .font(.subheadline)
                        .lineLimit(2)
                }
                Text([title.kind, title.year].compactMap(\.self).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func search() async {
        titles = nil
        failure = nil
        do {
            let found = try await MangaLibClient.shared.search(query)
            // a full match first, the rest in the order of the site
            let exact = found.filter { $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame }
            titles = exact + found.filter { !exact.contains($0) }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

private struct SiteCover: View {

    let url: URL?

    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .frame(width: 56, height: 84)
            .clipShape(.rect(cornerRadius: Waywatch.Radius.sm))
            .accessibilityHidden(true)
            .task(id: url) {
                // without a cover the names are still enough to choose
                guard let url, let data = try? await MangaLibClient.shared.cover(at: url) else { return }
                image = UIImage(data: data)
            }
    }
}
