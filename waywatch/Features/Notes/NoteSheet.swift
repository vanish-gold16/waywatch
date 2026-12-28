//
//  NoteSheet.swift
//  waywatch
//
//  A new note right from the reader, the player or a list of episodes, and under it what is already written
//  about the same chapter or episode.
//
//  Both players show it without the surroundings of the app, so the library is taken from the work itself
//
import SwiftData
import SwiftUI

struct NoteSheet: View {

    let item: LibraryItem
    let place: NotePlace
    /// What is already written about this chapter or episode
    let notes: [Note]
    /// To the page or the moment of another note
    let onOpen: (Note) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @FocusState private var isWriting: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("New note", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                        .focused($isWriting)
                } header: {
                    Text(place.spot ?? "About the whole \(item.type.unit ?? item.type.title.lowercased())")
                }
                if !notes.isEmpty {
                    Section(place.partTitle.isEmpty ? "Written Before" : "In \(place.partTitle)") {
                        ForEach(notes) { note in
                            NoteRow(note: note) {
                                onOpen(note)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .monospacedDigit()
            .navigationTitle(place.partTitle.isEmpty ? "Note" : place.partTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        item.modelContext?.addNote(written, at: place, to: item)
                        // opened again before it is gone, the sheet would still have the old text in it
                        text = ""
                        dismiss()
                    }
                    .disabled(written.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        // a swipe must not take away what is typed
        .interactiveDismissDisabled(!written.isEmpty)
        // the keyboard would cover what is there to read
        .onAppear { isWriting = notes.allSatisfy { $0.spot != place.spot } }
    }

    private var written: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Changes a note that is already there
private struct NoteEditor: View {

    let note: Note

    @Environment(\.dismiss) private var dismiss

    @State private var text: String
    @FocusState private var isWriting: Bool

    init(note: Note) {
        self.note = note
        _text = State(initialValue: note.text)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Note", text: $text, axis: .vertical)
                    .lineLimit(3...)
                    .focused($isWriting)
            }
            .navigationTitle([note.partTitle.nonEmpty, note.spot].compactMap(\.self).joined(separator: ", ").nonEmpty ?? "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        note.text = written
                        note.modelContext?.saveNow()
                        dismiss()
                    }
                    .disabled(written.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(written != note.text)
        .onAppear { isWriting = true }
    }

    private var written: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// A tap goes to the page or the moment, everything else is behind a swipe or a long touch
struct NoteRow: View {

    let note: Note
    /// nil when there is nothing to open it in any more
    let onOpen: (() -> Void)?

    @State private var isEditing = false

    var body: some View {
        Button { onOpen?() } label: {
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                HStack(alignment: .firstTextBaseline) {
                    if let spot = note.spot {
                        Text(spot)
                            .fontWeight(.semibold)
                            .foregroundStyle(onOpen == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                    }
                    // the players are outside of the app and its language
                    Text(note.createdAt.formatted(.dateTime.day().month().year().locale(.interface)))
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                Text(note.text)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { isEditing = true }
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = note.text }
            Button("Delete", systemImage: "trash", role: .destructive) { note.modelContext?.deleteNote(note) }
        }
        // nobody can bring a note back, so one careless swipe is not enough
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { note.modelContext?.deleteNote(note) }
            Button("Edit", systemImage: "pencil") { isEditing = true }
        }
        .sheet(isPresented: $isEditing) { NoteEditor(note: note) }
    }
}

extension View {
    /// Notes about an episode from a list, where no video is on yet
    func notesSheet(for episode: Binding<Episode?>, in episodes: [Episode], of item: LibraryItem,
                    onPlay: @escaping (Episode, Double) -> Void) -> some View {
        modifier(EpisodeNotes(episode: episode, episodes: episodes, item: item, onPlay: onPlay))
    }
}

private struct EpisodeNotes: ViewModifier {

    @Binding var episode: Episode?
    let episodes: [Episode]
    let item: LibraryItem
    let onPlay: (Episode, Double) -> Void

    /// The player opens once the sheet is gone: it would go away together with the sheet
    @State private var wanted: (episode: Episode, second: Double)?

    func body(content: Content) -> some View {
        content.sheet(item: $episode) {
            if let wanted { onPlay(wanted.episode, wanted.second) }
            wanted = nil
        } content: { episode in
            NoteSheet(item: item, place: NotePlace(episode, in: episodes, of: item),
                      notes: item.notes(among: episodes)[episode.id] ?? []) { wanted = (episode, $0.second ?? 0) }
        }
    }
}

/// On a chapter or an episode that something is written about
struct NoteMark: View {
    var body: some View {
        Image(systemName: "note.text")
            .foregroundStyle(.secondary)
            .accessibilityLabel("Has notes")
    }
}

extension [Note] {
    /// Of the button that opens `NoteSheet`
    var buttonIcon: String { isEmpty ? "note.text.badge.plus" : "note.text" }
    var buttonTitle: String { isEmpty ? "Add Note" : "Notes" }
}
