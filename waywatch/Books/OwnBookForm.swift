//
//  OwnBookForm.swift
//  waywatch
//
//  A book that no catalog has. Files often carry a wrong title or none, so both names can be corrected
//
import SwiftData
import SwiftUI

struct OwnBookForm: View {

    let draft: BookDraft
    /// The book that has got the file
    let onAdd: (Media) -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var title: String
    @State private var author: String
    @State private var failure: String?

    init(draft: BookDraft, onAdd: @escaping (Media) -> Void) {
        self.draft = draft
        self.onAdd = onAdd
        _title = State(initialValue: draft.title)
        _author = State(initialValue: draft.author ?? "")
    }

    var body: some View {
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
                Text("The book can still be found in the catalog later. Your progress and journal will stay with it.")
                    .multilineTextAlignment(.leading)
            }
            .multilineTextAlignment(.trailing)
        }
        .navigationTitle("New Book")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) { add() }
                    .disabled(name.isEmpty)
            }
        }
        .bookFailure($failure)
    }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        do {
            onAdd(try modelContext.addBook(draft, title: name, author: author.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty).media)
        } catch {
            failure = error.localizedDescription
        }
    }
}
