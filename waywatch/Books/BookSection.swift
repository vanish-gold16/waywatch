//
//  BookSection.swift
//  waywatch
//
//  The user's own file on the detail screen and the way into the reader. Needs no site, so nothing
//  switches it off
//
import SwiftData
import SwiftUI

struct BookSection: View {

    let item: LibraryItem
    @Binding var isReading: Bool
    /// The screen shows the sheet, not a row here: when a row turns into another one, its sheet goes away with it
    @Binding var isLinking: Bool

    @Environment(\.modelContext) private var modelContext

    @State private var isPicking = false
    @State private var isDeleting = false
    @State private var isBusy = false
    @State private var failure: String?

    var body: some View {
        Section("Read") {
            if item.bookURL != nil {
                Button(readTitle, systemImage: "book") { isReading = true }
                    .disabled(isBusy)
            }
            row
                .disabled(isBusy)
                .fileImporter(isPresented: $isPicking, allowedContentTypes: BookDraft.types) { result in
                    switch result {
                    case .success(let url): bring(url)
                    case .failure(let error): failure = error.localizedDescription
                    }
                }
                .bookFailure($failure)
            if item.media.isOwn {
                Button("Find in Catalog", systemImage: "magnifyingglass") { isLinking = true }
                    .disabled(isBusy)
            }
        }
    }

    private var readTitle: String {
        guard item.openPosition > 0 else { return item.status == .completed ? "Read Again" : "Read" }
        guard let count = item.unitCount else { return "Continue" }
        return "Continue from Page \(BookProgress(pageCount: count, reached: 0, place: item.openPosition).page + 1)"
    }

    @ViewBuilder
    private var row: some View {
        if let file = item.bookURL {
            Menu {
                ShareLink(item: file)
                Button("Replace…", systemImage: "arrow.triangle.2.circlepath") { isPicking = true }
                if !item.media.isOwn {
                    Button("Move to Another Book…", systemImage: "arrow.right.doc.on.clipboard") { isLinking = true }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { isDeleting = true }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                        Text(file.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize)?.fileSize ?? "")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isBusy {
                        ProgressView()
                    } else {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .fileRemovalDialog(for: item, isPresented: $isDeleting)
        } else {
            Button { isPicking = true } label: {
                HStack {
                    Label("Add EPUB or PDF", systemImage: "doc.badge.plus")
                    if isBusy {
                        Spacer()
                        ProgressView()
                    }
                }
            }
        }
    }

    private func bring(_ url: URL) {
        isBusy = true
        Task {
            do {
                let draft = try await BookDraft(copying: url)
                // the book may have left the library meanwhile
                if item.isDeleted || item.modelContext == nil { draft.discard() } else { try modelContext.attach(draft, to: item) }
            } catch {
                failure = error.localizedDescription
            }
            isBusy = false
        }
    }
}
