//
//  BookSection.swift
//  waywatch
//
//  The user's own file on the detail screen. Needs no site, so nothing switches it off
//
import SwiftUI

struct BookSection: View {

    let item: LibraryItem
    /// The big button of the screen can be about this already
    let offersFile: Bool
    /// The new file is being looked into
    let isBusy: Bool
    /// The screen shows the picker and the sheet, not a row here: when a row turns into another one, they go away with it
    @Binding var isPicking: Bool
    @Binding var isLinking: Bool

    @State private var isDeleting = false

    var body: some View {
        let hasFile = item.bookURL != nil
        if hasFile || offersFile || item.media.isOwn {
            Section("Your File") {
                if hasFile || offersFile { row }
                if item.media.isOwn { Button("Find in Catalog", systemImage: "magnifyingglass") { isLinking = true } }
            }
            .disabled(isBusy)
        }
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
}
