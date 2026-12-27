//
//  AddsFiles.swift
//  waywatch
//
//  The button for a file of one's own, a video or a book, and everything that follows from it
//
import SwiftUI

extension View {

    /// A new work opens at once
    func addsFiles(to path: Binding<NavigationPath>) -> some View { modifier(AddsFiles(path: path)) }

    func fileFailure(_ message: Binding<String?>) -> some View {
        alert("Can’t Add the File", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// Files that another app has sent. They arrive as copies in a folder of ours, and nobody else would clean it up
enum Inbox {

    private static let folder = URL.documentsDirectory.appending(path: "Inbox")

    static func open(_ url: URL) {
        if BookDraft.type(of: url.lastPathComponent) == nil { VideoDesk.shared.bring(url) } else { BookDesk.shared.bring(url) }
    }

    /// Any other file is left alone
    static func clean(_ url: URL) {
        // the whole path: a folder of the user in Files can have the same name
        guard url.resolvingSymlinksInPath().path.hasPrefix(folder.resolvingSymlinksInPath().path + "/") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// What nobody waits for: the app can be closed before the user has said which movie it is
    static func tidy() {
        let books = BookDesk.shared, videos = VideoDesk.shared
        guard !books.isBusy, books.draft == nil, !videos.isBusy, videos.draft == nil, VideoImports.shared.queue.jobs.isEmpty else { return }
        let left = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in left { try? FileManager.default.removeItem(at: file) }
    }
}

private struct AddsFiles: ViewModifier {

    @Binding var path: NavigationPath

    @State private var isPicking = false

    func body(content: Content) -> some View {
        @Bindable var books = BookDesk.shared
        @Bindable var videos = VideoDesk.shared
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if books.isBusy || videos.isBusy {
                        ProgressView()
                    } else {
                        Button("Add a Video or a Book", systemImage: "doc.badge.plus") { isPicking = true }
                    }
                }
            }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: VideoDraft.types + BookDraft.types) { result in
                switch result {
                case .success(let url): Inbox.open(url)
                case .failure(let error): videos.failure = error.localizedDescription
                }
            }
            // in place of whatever is open there, it may be this very work
            .sheet(item: $books.draft) { draft in
                WorkSheet(.book(draft)) { path = NavigationPath([$0]) }
            }
            .sheet(item: $videos.draft) { draft in
                WorkSheet(.video(draft)) {
                    videos.isTaken = true
                    path = NavigationPath([$0])
                }
            }
            .fileFailure($books.failure)
            .fileFailure($videos.failure)
    }
}
