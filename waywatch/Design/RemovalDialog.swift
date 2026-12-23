//
//  RemovalDialog.swift
//  waywatch
//
//  Asks before a work goes away together with its journal and downloads
//
import SwiftData
import SwiftUI

extension View {
    func removalDialog(for item: LibraryItem?, isPresented: Binding<Bool>) -> some View {
        modifier(RemovalDialog(item: item, isPresented: isPresented))
    }
}

extension LibraryItem {
    /// Whether something goes away that can't be brought back by adding the work again
    var asksBeforeRemoval: Bool { sessions?.isEmpty == false || readingSlug != nil }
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
            let time = "\(item.secondsSpent.timeSpent) of logged time"
            if item.readingSlug == nil {
                Text("\(time) will be removed too.")
            } else {
                Text("\(time) and the downloaded chapters will be removed too.")
            }
        }
    }
}
