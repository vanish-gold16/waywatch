//
//  VideoSection.swift
//  waywatch
//
//  The user's own file on the screen of a movie. Needs no site, so nothing switches it off
//
import SwiftData
import SwiftUI

struct VideoSection: View {

    let item: LibraryItem
    /// The screen shows the sheet, not a row here: when a row turns into another one, its sheet goes away with it
    @Binding var isLinking: Bool

    @Environment(\.modelContext) private var modelContext

    @State private var isPicking = false
    @State private var isDeleting = false
    @State private var isBusy = false
    @State private var failure: String?

    private var imports: VideoImports { .shared }
    private var work: String { item.media.id }

    var body: some View {
        Section("Watch") {
            if item.videoURL != nil {
                Button(playTitle, systemImage: "play.fill") { play() }
            }
            row
                .disabled(isBusy)
                .fileImporter(isPresented: $isPicking, allowedContentTypes: VideoDraft.types) { result in
                    switch result {
                    case .success(let url): bring(url)
                    case .failure(let error): failure = error.localizedDescription
                    }
                }
                .fileFailure($failure)
                .task(id: VideoStore.shared.version) { await measure() }
            if imports.failure(of: work) != nil { DownloadFailure(queue: imports.queue) }
            // a file on its way would come to a movie that isn't there any more
            if item.media.isOwnMovie, item.videoURL != nil, imports.job(of: work) == nil {
                Button("Find in Catalog", systemImage: "magnifyingglass") { isLinking = true }
            }
        }
    }

    @ViewBuilder
    private var row: some View {
        if let job = imports.job(of: work), let status = imports.status(of: work) {
            HStack {
                about(job.fileName, detail: "Adding…")
                Spacer()
                DownloadButton(status: status) {} cancel: { imports.cancel(work) } delete: {}
                    .accessibilityLabel("Cancel")
            }
        } else if let file = item.videoURL {
            Menu {
                ShareLink(item: file)
                Button("Replace…", systemImage: "arrow.triangle.2.circlepath") { isPicking = true }
                if !item.media.isOwnMovie {
                    Button("Move to Another Movie…", systemImage: "arrow.right.doc.on.clipboard") { isLinking = true }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { isDeleting = true }
            } label: {
                HStack {
                    about(file.lastPathComponent, detail: (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize)?.fileSize ?? "")
                    Spacer()
                    if isBusy {
                        ProgressView()
                    } else {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .confirmationDialog("Delete \(file.lastPathComponent)?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { VideoStore.shared.deleteFile(of: work) }
            } message: {
                Text("This is your own file, and the app can’t download it again. Your place and journal stay.")
            }
        } else {
            Button { isPicking = true } label: {
                HStack {
                    Label("Add Video File", systemImage: "doc.badge.plus")
                    if isBusy {
                        Spacer()
                        ProgressView()
                    }
                }
            }
        }
    }

    private func about(_ name: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Watching

    /// "Continue from 1:12:40"
    private var playTitle: String {
        let second = item.place(in: .movie)
        if second > 0 {
            return "Continue from \(Duration.seconds(second).formatted(.time(pattern: second < 3600 ? .minuteSecond : .hourMinuteSecond)))"
        }
        return item.status == .completed ? "Watch Again" : "Watch"
    }

    private func play() {
        // a picture in picture can still be on
        Player.shared.close()
        Player.shared.open(Sitting(.movie, at: item.place(in: .movie), in: [.movie], of: item, on: nil, context: modelContext))
    }

    // MARK: - File

    private func bring(_ url: URL) {
        isBusy = true
        Task {
            do {
                let draft = try await VideoDraft(url)
                // the movie may have left the library meanwhile
                if !item.isDeleted, item.modelContext != nil { modelContext.give(draft, to: item.media) }
            } catch {
                failure = error.localizedDescription
            }
            isBusy = false
        }
    }

    /// The catalog doesn't know every length. A movie of the user's own is as long as the file it has now
    private var needsMeasuring: Bool { item.unitMinutes == nil || item.media.isOwnMovie }

    private func measure() async {
        guard needsMeasuring, let file = item.videoURL, let facts = try? await VideoFacts.read(file),
              !Task.isCancelled, needsMeasuring, item.unitMinutes != facts.minutes else { return }
        item.unitMinutes = facts.minutes
        modelContext.saveNow()
    }
}
