//
//  NewBookSheet.swift
//  waywatch
//
//  A book that comes from a file. Files often carry a wrong title or none, so both names can be corrected
//
import SwiftData
import SwiftUI

struct NewBookSheet: View {

    let draft: BookDraft
    /// The book that has got the file
    let onAdd: (Media) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [LibraryItem]

    @State private var title: String
    @State private var author: String
    @State private var isAdded = false
    @State private var failure: String?

    init(draft: BookDraft, onAdd: @escaping (Media) -> Void) {
        self.draft = draft
        self.onAdd = onAdd
        _title = State(initialValue: draft.title)
        _author = State(initialValue: draft.author ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PosterView(media: Media(sourceId: 0, type: .book, name: title, poster: BookStore.cover(in: draft.folder)),
                               height: 200, cornerRadius: Waywatch.Radius.md)
                        .shadow(radius: 8, y: 4)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                Section {
                    LabeledContent("Title") { TextField("Title", text: $title, axis: .vertical) }
                    LabeledContent("Author") { TextField("Unknown", text: $author, axis: .vertical) }
                } footer: {
                    Text(facts)
                }
                .multilineTextAlignment(.trailing)
                if let known {
                    Section("Already in Your Library") {
                        MediaRow(media: known.media)
                        if known.bookURL == nil {
                            Button("Add the File to This Book", systemImage: "doc.badge.plus") {
                                add { try modelContext.attach(draft, to: known); return known }
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Book")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { add { try modelContext.addBook(draft, title: name, author: writer) } }
                        .disabled(name.isEmpty)
                }
            }
        }
        .bookFailure($failure)
        .onDisappear { if !isAdded { draft.discard() } }
    }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var writer: String? { author.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }

    /// "EPUB · 412 pages · 1.2 MB"
    private var facts: String {
        let size = (try? draft.file.resourceValues(forKeys: [.fileSizeKey]).fileSize)?.fileSize
        let pages = draft.pageCount.map { "\($0) page\($0 == 1 ? "" : "s")" }
        return [draft.isPDF ? "PDF" : "EPUB", pages, size].compactMap(\.self).joined(separator: " · ")
    }

    /// The same title, and an author with a name in common: "Булгаков М. А." and "Михаил Булгаков"
    private var known: LibraryItem? {
        let title = name.words, author = Set(author.words)
        return items.first { item in
            guard item.type == .book, item.name.words == title else { return false }
            let other = Set((item.creator ?? "").words)
            return author.isEmpty || other.isEmpty || !author.isDisjoint(with: other)
        }
    }

    private func add(_ action: () throws -> LibraryItem) {
        do {
            let item = try action()
            isAdded = true
            dismiss()
            onAdd(item.media)
        } catch {
            failure = error.localizedDescription
        }
    }
}
