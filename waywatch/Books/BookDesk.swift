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

    /// Another app's file arrives as a copy in here, and nobody else would clean it up
    private static let inbox = URL.documentsDirectory.appending(path: "Inbox")

    func bring(_ url: URL) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            do {
                draft = try await BookDraft(copying: url)
            } catch {
                failure = error.localizedDescription
            }
            // the whole path: a folder of the user in Files can have the same name
            if url.resolvingSymlinksInPath().path.hasPrefix(Self.inbox.resolvingSymlinksInPath().path + "/") {
                try? FileManager.default.removeItem(at: url)
            }
            isBusy = false
        }
    }
}

extension View {
    /// The button for a file of one's own, and everything that follows from it. A new book opens at once
    func addsBooks(to path: Binding<NavigationPath>) -> some View { modifier(AddsBooks(path: path)) }
}

private struct AddsBooks: ViewModifier {

    @Binding var path: NavigationPath

    @State private var isPicking = false

    func body(content: Content) -> some View {
        @Bindable var desk = BookDesk.shared
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if desk.isBusy {
                        ProgressView()
                    } else {
                        Button("Add EPUB or PDF", systemImage: "book.badge.plus") { isPicking = true }
                    }
                }
            }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: BookDraft.types) { result in
                switch result {
                case .success(let url): desk.bring(url)
                case .failure(let error): desk.failure = error.localizedDescription
                }
            }
            .sheet(item: $desk.draft) { draft in
                // in place of whatever is open there, it may be this very book
                NewBookSheet(draft: draft) { path = NavigationPath([$0]) }
            }
            .bookFailure($desk.failure)
    }
}

extension View {
    func bookFailure(_ message: Binding<String?>) -> some View {
        alert("Can’t Add the File", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
