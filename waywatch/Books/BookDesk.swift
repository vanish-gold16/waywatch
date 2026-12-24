//
//  BookDesk.swift
//  waywatch
//
//  A file whose book is not in the library yet: picked on the Library screen or sent from another app
//
import SwiftUI

@Observable
final class BookDesk {

    static let shared = BookDesk()

    private(set) var isBusy = false
    /// Waits for the user to look at the title and the author
    var draft: BookDraft?
    var failure: String?

    func bring(_ url: URL) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            do {
                draft = try await BookDraft(copying: url)
            } catch {
                failure = error.localizedDescription
            }
            Inbox.clean(url)
            isBusy = false
        }
    }
}

extension View {
    func bookFailure(_ message: Binding<String?>) -> some View {
        fileFailure(message)
    }
}
