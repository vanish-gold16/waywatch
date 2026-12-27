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
    /// Waits for the user to say which book it is. By the time it goes away the book has taken what it needs
    var draft: BookDraft? {
        didSet { if oldValue?.id != draft?.id { oldValue?.discard() } }
    }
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
