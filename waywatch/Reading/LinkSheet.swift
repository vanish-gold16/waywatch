//
//  LinkSheet.swift
//  waywatch
//
//  Finds a work from the library on the site. The user confirms the match:
//  fan comics often carry the very same name, and a series can start anew under the old one
//
import SwiftData
import SwiftUI

struct LinkSheet: View {

    let item: LibraryItem
    let site: ReadingSite

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var text: String
    @State private var query: String
    @State private var titles: [SiteTitle]?
    @State private var failure: String?

    init(item: LibraryItem, site: ReadingSite) {
        self.item = item
        self.site = site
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
                    if site == .uniComics, !titles.isEmpty {
                        // the search goes through both names of every title on the site
                        Text("Not here? Try the Russian name, or only a part of it.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(titles) { title in
                        Button {
                            modelContext.link(item, to: title.slug)
                            dismiss()
                        } label: {
                            TitleRow(title: title, site: site)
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
            .navigationTitle("Find on \(site.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
            }
        }
        .task(id: query) { await search() }
    }

    private func search() async {
        titles = nil
        failure = nil
        do {
            let found = try await site.source.search(query)
            guard !Task.isCancelled else { return }
            // a full match first, the rest in the order of the site
            let exact = found.filter { $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame }
            titles = exact + found.filter { !exact.contains($0) }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

private struct TitleRow: View {

    let title: SiteTitle
    let site: ReadingSite

    /// with what the search has left out, once it is loaded
    @State private var full: SiteTitle?

    var body: some View {
        let title = full ?? title
        HStack(spacing: Waywatch.Space.x3) {
            if let cover = title.cover { SiteCover(url: cover, site: site) }
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(title.name)
                    .font(.headline)
                    .lineLimit(2)
                if let localName = title.localName {
                    Text(localName)
                        .font(.subheadline)
                        .lineLimit(2)
                }
                let facts = [title.kind, title.year].compactMap(\.self)
                // a space keeps the height of the row while they are on their way
                Text(facts.isEmpty ? " " : facts.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        // the names are enough to choose when this doesn't work out
        .task(id: title.slug) { full = try? await site.source.details(of: title) }
    }
}

private struct SiteCover: View {

    let url: URL
    let site: ReadingSite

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
                guard let data = try? await site.source.cover(at: url) else { return }
                image = UIImage(data: data)
            }
    }
}
