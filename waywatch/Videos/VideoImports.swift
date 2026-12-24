//
//  VideoImports.swift
//  waywatch
//
//  Videos on their way from Files into the app. From another disk or from iCloud it takes minutes,
//  so they wait in a queue like downloads do
//
import Foundation
import Observation

@Observable
final class VideoImports {

    static let shared = VideoImports()

    struct Job: Codable, Hashable {
        let place: VideoPlace
        let fileName: String
        /// Finds the file and opens the way to it again, also after the app was closed
        let bookmark: Data
    }

    let queue = DownloadQueue<Job>(name: "videos", action: "Adding", title: \.fileName) { job, report in
        do {
            try await bring(job, report: report)
        } catch {
            shared.failedWork = job.place.work
            throw error
        }
    }

    private var failedWork: String?

    /// On the same disk as the library, so a finished copy moves there in an instant
    nonisolated static let workshop = FileManager.default.temporaryDirectory.appending(path: "Videos", directoryHint: .isDirectory)

    private init() {
        // half of a movie, or a copy with subtitles, left when the app was closed in the middle of the work
        try? FileManager.default.removeItem(at: Self.workshop)
    }

    /// Why a file of this very work isn't here
    func failure(of work: String) -> String? { failedWork == work ? queue.failure : nil }

    func status(of job: Job) -> DownloadButton.Status { job == queue.jobs.first ? .loading(queue.progress) : .waiting }

    /// What is on its way to this work
    func jobs(of work: String) -> [Job] { queue.jobs.filter { $0.place.work == work } }

    // MARK: - Actions

    /// Only the last file picked for a movie or an episode is brought
    func add(_ files: [(draft: VideoDraft, place: VideoPlace)]) {
        for file in files { cancel { $0 == file.place } }
        queue.add(files.map { Job(place: $0.place, fileName: $0.draft.fileName, bookmark: $0.draft.bookmark) })
    }

    func cancel(_ work: String) { cancel { $0.work == work } }

    func cancel(where isUnwanted: (VideoPlace) -> Bool) {
        let unwanted = queue.jobs.filter { isUnwanted($0.place) }
        guard !unwanted.isEmpty else { return }
        queue.remove { isUnwanted($0.place) }
        for job in unwanted { try? Inbox.clean(source(of: job)) }
    }

    // MARK: - Work

    private func source(of job: Job) throws -> URL { try Self.source(of: job) }

    private static func source(of job: Job) throws -> URL {
        var isStale = false
        return try URL(resolvingBookmarkData: job.bookmark, bookmarkDataIsStale: &isStale)
    }

    /// The picked file stays where it was
    private static func bring(_ job: Job, report: (Double) -> Void) async throws {
        let source = try source(of: job)
        let isOutside = source.startAccessingSecurityScopedResource()
        defer { if isOutside { source.stopAccessingSecurityScopedResource() } }

        try FileManager.default.createDirectory(at: workshop, withIntermediateDirectories: true)
        let draft = workshop.appending(path: "\(UUID().uuidString).\(source.pathExtension)")
        try await BigFile.copy(source, to: draft, report: report)
        do {
            // a file that was still in iCloud is looked into for the first time
            let facts = try await VideoFacts.read(draft)
            try Task.checkCancellation()
            try VideoStore.shared.keep(draft, named: job.fileName, picture: facts.picture, of: job.place)
        } catch {
            try? FileManager.default.removeItem(at: draft)
            throw error
        }
        Inbox.clean(source)
    }
}
