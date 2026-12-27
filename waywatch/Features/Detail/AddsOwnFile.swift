//
//  AddsOwnFile.swift
//  waywatch
//
//  The file of a movie or a book that is already in the library. The big button of the screen and the row with
//  the file both ask for it, so the picker belongs to the screen. For episodes there is `addsEpisodes`
//
import SwiftData
import SwiftUI

extension View {

    /// `isBusy` while the file is being looked into
    @ViewBuilder
    func addsOwnFiles(to item: LibraryItem?, of type: MediaType, isPicking: Binding<Bool>, isBusy: Binding<Bool>) -> some View {
        switch type {
        case .movie, .book: modifier(AddsOwnFile(item: item, isPicking: isPicking, isBusy: isBusy))
        case .show, .anime: addsEpisodes(to: item, isPicking: isPicking)
        case .manga, .comic, .game, .album: self
        }
    }
}

private struct AddsOwnFile: ViewModifier {

    let item: LibraryItem?
    @Binding var isPicking: Bool
    @Binding var isBusy: Bool

    @Environment(\.modelContext) private var modelContext

    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPicking, allowedContentTypes: item?.type == .book ? BookDraft.types : VideoDraft.types) { result in
                switch result {
                case .success(let url): if let item { bring(url, to: item) }
                case .failure(let error): failure = error.localizedDescription
                }
            }
            .fileFailure($failure)
    }

    private func bring(_ url: URL, to item: LibraryItem) {
        isBusy = true
        Task {
            do {
                if item.type == .book {
                    let draft = try await BookDraft(copying: url)
                    // the work may have left the library meanwhile
                    if item.isGone { draft.discard() } else { try modelContext.attach(draft, to: item) }
                } else {
                    let draft = try await VideoDraft(url)
                    if !item.isGone { modelContext.give([(draft, .movie)], to: item.media) }
                }
            } catch {
                failure = error.localizedDescription
            }
            isBusy = false
        }
    }
}

private extension LibraryItem {
    var isGone: Bool { isDeleted || modelContext == nil }
}
