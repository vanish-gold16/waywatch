//
//  RemovalDialog.swift
//  waywatch
//
//  Asks before a work goes away together with its journal and downloads, and before a file does that
//  nobody can download again
//
import SwiftData
import SwiftUI

extension View {
    func removalDialog(for item: LibraryItem?, isPresented: Binding<Bool>) -> some View {
        modifier(RemovalDialog(item: item, isPresented: isPresented))
    }

    /// For the user's own book
    func fileRemovalDialog(for item: LibraryItem, isPresented: Binding<Bool>) -> some View {
        modifier(FileRemovalDialog(item: item, isPresented: isPresented))
    }
}

extension LibraryItem {
    fileprivate var ownFile: URL? { bookURL ?? videoURL }

    /// Whether something goes away that can't be brought back by adding the work again
    var asksBeforeRemoval: Bool { !losses.isEmpty }

    /// Only what is really there
    fileprivate var losses: [String] {
        var losses: [String] = []
        if score != nil { losses.append("your score") }
        if finishedAt != nil { losses.append("the day you finished it") }
        if hasSessions { losses.append("\(logged.reduce(0) { $0 + $1.seconds }.timeSpent) of logged time") }
        if !downloads.isEmpty { losses.append("the downloads") }
        if ownFile != nil { losses.append("your own file") }
        if !readChapters.isEmpty {
            losses.append("the marks on read \(type.unit ?? "chapter")s")
        } else if progress > 0, status != .completed {
            losses.append("your progress")
        }
        return losses
    }
}

private struct RemovalDialog: ViewModifier {

    let item: LibraryItem?
    @Binding var isPresented: Bool

    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Remove \(item?.name ?? "")?", isPresented: $isPresented, titleVisibility: .visible, presenting: item
        ) { item in
            Button("Remove", role: .destructive) { modelContext.removeFromLibrary(item.media) }
        } message: { item in
            let losses = "Along with \(item.losses.formatted(.list(type: .and).locale(.interface)))."
            Text(item.ownFile == nil ? losses : "\(losses) The app can’t download the file again.")
        }
    }
}

private struct FileRemovalDialog: ViewModifier {

    let item: LibraryItem
    @Binding var isPresented: Bool

    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Delete \(item.bookURL?.lastPathComponent ?? "")?", isPresented: $isPresented, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { modelContext.deleteBookFile(of: item) }
        } message: {
            Text("This is your own file, and the app can’t download it again. Your progress and journal stay.")
        }
    }
}
