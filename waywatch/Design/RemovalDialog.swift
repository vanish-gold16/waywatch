//
//  RemovalDialog.swift
//  waywatch
//
//  Asks before a work goes away together with the time logged for it
//
import SwiftData
import SwiftUI

extension View {
    func removalDialog(for item: LibraryItem?, isPresented: Binding<Bool>) -> some View {
        modifier(RemovalDialog(item: item, isPresented: isPresented))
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
            Text("\(item.secondsSpent.timeSpent) of logged time will be removed too.")
        }
    }
}
