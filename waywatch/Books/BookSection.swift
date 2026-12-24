//
//  BookSection.swift
//  waywatch
//
//  The user's own file on the detail screen. Needs no site, so nothing switches it off
//
import SwiftData
import SwiftUI

struct BookSection: View {

    let item: LibraryItem

    @Environment(\.modelContext) private var modelContext

    @State private var isPicking = false
    @State private var isDeleting = false
    @State private var isBusy = false
    @State private var failure: String?

    var body: some View {
        Section("File") {
            row
                .disabled(isBusy)
                .fileImporter(isPresented: $isPicking, allowedContentTypes: BookDraft.types) { result in
                    switch result {
                    case .success(let url): bring(url)
                    case .failure(let error): failure = error.localizedDescription
                    }
                }
                .bookFailure($failure)
        }
    }

    @ViewBuilder
    private var row: some View {
        if let file = item.bookURL {
            Menu {
                ShareLink(item: file)
                Button("Replace…", systemImage: "arrow.triangle.2.circlepath") { isPicking = true }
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
            .confirmationDialog("Delete \(file.lastPathComponent)?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { modelContext.deleteBookFile(of: item) }
            } message: {
                Text("This is your own file, and the app can’t download it again. Your progress and journal stay.")
            }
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
