//
//  SubtitlesMenu.swift
//  waywatch
//
//  Subtitles of the user's own videos: added from files and deleted one by one
//
import SwiftUI

/// What can be done with the subtitles of one video
struct SubtitlesMenu: View {

    let files: [URL]
    @Binding var isPicking: Bool
    @Binding var unwanted: URL?

    var body: some View {
        Button("Add Subtitles…", systemImage: "plus") { isPicking = true }
        ForEach(files, id: \.self) { file in
            Button(role: .destructive) { unwanted = file } label: {
                Label("Delete \(Subtitles.languageName(of: Subtitles.language(of: file)))", systemImage: "trash")
                // there can be two in one language
                Text(VideoStore.ownName(of: file))
            }
        }
    }
}

extension View {

    /// Lets the user pick the files. What they belong to is nil when it can't be told
    func addsSubtitles(isPicking: Binding<Bool>, to place: @escaping (URL) -> VideoPlace?) -> some View {
        modifier(AddsSubtitles(isPicking: isPicking, place: place))
    }

    func subtitlesRemovalDialog(for file: Binding<URL?>) -> some View {
        confirmationDialog(
            "Delete the \(file.wrappedValue.map { Subtitles.languageName(of: Subtitles.language(of: $0)) } ?? "") subtitles?",
            isPresented: Binding { file.wrappedValue != nil } set: { if !$0 { file.wrappedValue = nil } },
            titleVisibility: .visible, presenting: file.wrappedValue
        ) { file in
            Button("Delete", role: .destructive) { VideoStore.shared.delete(subtitles: file) }
        } message: { _ in
            Text("This is your own file, and the app can’t download it again. The video stays.")
        }
    }
}

private struct AddsSubtitles: ViewModifier {

    @Binding var isPicking: Bool
    let place: (URL) -> VideoPlace?

    /// A file can still be in iCloud
    @State private var isBusy = false
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .disabled(isBusy)
            .overlay { if isBusy { ProgressView() } }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: Subtitles.types, allowsMultipleSelection: true) { result in
                switch result {
                case .success(let files): add(files)
                case .failure(let error): failure = error.localizedDescription
                }
            }
            .fileFailure($failure)
    }

    private func add(_ files: [URL]) {
        isBusy = true
        Task {
            var failures: [String] = []
            for file in files {
                do {
                    guard let place = place(file) else { throw Subtitles.Failure.noEpisode }
                    try await Subtitles.bring(file, to: place)
                } catch {
                    let reason = error.localizedDescription
                    failures.append(files.count == 1 ? reason : "\(file.lastPathComponent): \(reason)")
                }
            }
            isBusy = false
            failure = failures.joined(separator: "\n\n").nonEmpty
        }
    }
}
