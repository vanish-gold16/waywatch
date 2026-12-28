//
//  AddButton.swift
//  waywatch
//
//  At the end of a row with a work from a source: adds it to the library, or shows its status there
//
import SwiftUI

struct AddButton: View {

    let media: Media
    /// nil when the work isn't in the library
    let item: LibraryItem?

    var body: some View {
        StatusMenu(media: media, status: item?.status) {
            Image(systemName: item?.status.icon ?? "plus.circle")
                .font(.title2)
                .foregroundStyle(item?.status.color ?? .accentColor)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(item?.status.title(for: media.type) ?? "Add to library")
    }
}
