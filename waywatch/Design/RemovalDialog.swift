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

    /// For the user's own files: all that the work has, or only those of one episode
    func fileRemovalDialog(for item: LibraryItem, episode: Episode? = nil, isPresented: Binding<Bool>) -> some View {
        modifier(FileRemovalDialog(item: item, episode: episode, isPresented: isPresented))
    }
}

extension LibraryItem {
    /// The book or the videos the user has added. Nobody can download them again
    var ownFiles: [URL] { [bookURL].compactMap(\.self) + videos }

    /// Whether something goes away that can't be brought back by adding the work again
    var asksBeforeRemoval: Bool { !losses.isEmpty }

    /// Only what is really there
    fileprivate var losses: [String] {
        var losses: [String] = []
        if score != nil { losses.append("your score") }
        if finishedAt != nil { losses.append("the day you finished it") }
        if hasSessions { losses.append("\(logged.reduce(0) { $0 + $1.seconds }.timeSpent) of logged time") }
        if let count = notes?.count.nonZero { losses.append(count == 1 ? "your note" : "\(count) notes") }
        if !downloads.isEmpty { losses.append("the downloads") }
        if !ownFiles.isEmpty { losses.append(ownFiles.count == 1 ? "your own file" : "\(ownFiles.count) files of your own") }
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
            let count = item.ownFiles.count
            Text(count == 0 ? losses : "\(losses) The app can’t download \(count == 1 ? "the file" : "the files") again.")
        }
    }
}

private struct FileRemovalDialog: ViewModifier {

    let item: LibraryItem
    let episode: Episode?
    @Binding var isPresented: Bool

    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        // nobody counts the files while there is no question
        let files = !isPresented ? [] : episode.map { [item.video(of: $0)].compactMap(\.self) } ?? item.ownFiles
        content.confirmationDialog("Delete \(name(of: files))?", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { modelContext.deleteFiles(of: item, episode: episode) }
        } message: {
            let own = files.count == 1
                ? "This is your own file, and the app can’t download it again."
                : "These are your own files, and the app can’t download them again."
            Text("\(own)\(hasSubtitles ? " The subtitles go too." : "") Your progress and journal stay.")
        }
    }

    private var hasSubtitles: Bool {
        guard isPresented, item.type.hasVideos else { return false }
        return !VideoStore.shared.subtitles(of: episode.map(item.videoPlace) ?? VideoPlace(work: item.media.id)).isEmpty
    }

    private func name(of files: [URL]) -> String {
        if let episode { return episode.title }
        guard files.count == 1 else { return "\(files.count) files of \(item.name)" }
        return item.type.hasEpisodes ? VideoStore.ownName(of: files[0]) : files[0].lastPathComponent
    }
}
