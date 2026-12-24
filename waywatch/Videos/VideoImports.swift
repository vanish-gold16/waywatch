//
//  VideoImports.swift
//  waywatch
//
//  Movies on their way from Files into the app. From another disk or from iCloud it takes minutes,
//  so they wait in a queue like downloads do
//
import Foundation
import Observation

@Observable
final class VideoImports {

    static let shared = VideoImports()

    struct Job: Codable, Equatable {
        /// `Media.id`
        let work: String
        let fileName: String
        /// Finds the file and opens the way to it again, also after the app was closed
        let bookmark: Data
    }

    let queue = DownloadQueue<Job>(name: "videos", action: "Adding", title: \.fileName) { job, report in
        do {
            try await bring(job, report: report)
        } catch {
            shared.failedWork = job.work
            throw error
        }
    }

    private var failedWork: String?

    /// On the same disk as the library, so a finished copy moves there in an instant
    private static let workshop = FileManager.default.temporaryDirectory.appending(path: "Videos", directoryHint: .isDirectory)

    private init() {
        // half of a movie, left when the app was closed in the middle of the work
        try? FileManager.default.removeItem(at: Self.workshop)
    }

    /// Why the file of this very movie isn't here
    func failure(of work: String) -> String? { failedWork == work ? queue.failure : nil }

    /// nil when nothing is on its way to this movie
    func status(of work: String) -> DownloadButton.Status? {
        guard let job = job(of: work) else { return nil }
        return job == queue.jobs.first ? .loading(queue.progress) : .waiting
    }

    func job(of work: String) -> Job? { queue.jobs.first { $0.work == work } }

    // MARK: - Actions

    /// Only the last file picked for a movie is brought
    func add(_ draft: VideoDraft, to work: String) {
        cancel(work)
        queue.add([Job(work: work, fileName: draft.fileName, bookmark: draft.bookmark)])
    }

    func cancel(_ work: String) {
        let unwanted = queue.jobs.filter { $0.work == work }
        guard !unwanted.isEmpty else { return }
        queue.remove { $0.work == work }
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
            try VideoStore.shared.keep(draft, named: job.fileName, picture: facts.picture, of: job.work)
        } catch {
            try? FileManager.default.removeItem(at: draft)
            throw error
        }
        Inbox.clean(source)
    }
}
