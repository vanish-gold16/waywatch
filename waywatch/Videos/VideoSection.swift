//
//  VideoSection.swift
//  waywatch
//
//  The user's own file on the screen of a movie. Shows have `EpisodeFilesSection` for that.
//  Needs no site, so nothing switches it off
//
import SwiftData
import SwiftUI

struct VideoSection: View {

    let item: LibraryItem
    /// The big button of the screen can be about this already
    let offersFile: Bool
    /// The new file is being looked into
    let isBusy: Bool
    /// The screen shows the picker and the sheet, not a row here: when a row turns into another one, they go away with it
    @Binding var isPicking: Bool
    @Binding var isLinking: Bool

    @Environment(\.modelContext) private var modelContext

    @State private var isDeleting = false

    private var imports: VideoImports { .shared }
    private var work: String { item.media.id }

    var body: some View {
        let jobs = imports.jobs(of: work), hasFile = item.videoURL != nil
        // a file on its way would come to a movie that isn't there any more
        let isLinkable = item.media.isOwn && jobs.isEmpty
        if hasFile || !jobs.isEmpty || offersFile || isLinkable {
            Section("Your File") {
                if hasFile || !jobs.isEmpty || offersFile {
                    row
                        .disabled(isBusy)
                        .task(id: VideoStore.shared.version) { await measure() }
                }
                if hasFile { SubtitlesRow(item: item) }
                if imports.failure(of: work) != nil { DownloadFailure(queue: imports.queue) }
                if isLinkable { Button("Find in Catalog", systemImage: "magnifyingglass") { isLinking = true } }
            }
        }
    }

    @ViewBuilder
    private var row: some View {
        if let job = imports.jobs(of: work).first {
            HStack {
                about(job.fileName, detail: "Adding…")
                Spacer()
                DownloadButton(status: imports.status(of: job)) {} cancel: { imports.cancel(work) } delete: {}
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
            .fileRemovalDialog(for: item, isPresented: $isDeleting)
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

    // MARK: - Length

    /// Until the catalog answers, or when it doesn't know. A movie of the user's own is as long as the file it has now
    private var needsMeasuring: Bool { item.unitMinutes == nil || item.media.isOwnMovie }

    private func measure() async {
        guard needsMeasuring, let file = item.videoURL, let facts = try? await VideoFacts.read(file),
              !Task.isCancelled, needsMeasuring, item.unitMinutes != facts.minutes else { return }
        item.unitMinutes = facts.minutes
        modelContext.saveNow()
    }
}

private struct SubtitlesRow: View {

    let item: LibraryItem

    @State private var isPicking = false
    @State private var unwanted: URL?

    var body: some View {
        let files = item.subtitles(of: .movie)
        Group {
            if files.isEmpty {
                Button("Add Subtitles", systemImage: "captions.bubble") { isPicking = true }
            } else {
                Menu {
                    SubtitlesMenu(files: files, isPicking: $isPicking, unwanted: $unwanted)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                            Text("Subtitles")
                            Text(languages(of: files))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "ellipsis")
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .foregroundStyle(.primary)
            }
        }
        .addsSubtitles(isPicking: $isPicking) { _ in item.videoPlace(of: .movie) }
        .subtitlesRemovalDialog(for: $unwanted)
    }

    /// "English, Russian"
    private func languages(of files: [URL]) -> String {
        files.map { Subtitles.languageName(of: Subtitles.language(of: $0)) }
            .formatted(.list(type: .and, width: .narrow).locale(.interface))
    }
}
