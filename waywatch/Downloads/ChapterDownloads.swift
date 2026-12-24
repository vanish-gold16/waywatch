//
//  ChapterDownloads.swift
//  waywatch
//
//  Chapters on the phone and on their way to it
//
import Foundation
import Observation

@Observable
final class ChapterDownloads {

    static let shared = ChapterDownloads()

    struct Job: Codable, Equatable {
        let chapter: Chapter
        let slug: String
    }

    let queue = DownloadQueue<Job>(name: "chapters", title: \.chapter.title) { job, report in
        try await ReadingStore.download(job.chapter, of: job.slug, progress: report)
        shared.saved[job.slug, default: []].insert(job.chapter.id)
    }

    /// Ids of the chapters on the phone, by title
    private var saved: [String: Set<Int>] = [:]

    func status(of chapter: Chapter, of slug: String) -> DownloadButton.Status {
        if isSaved(chapter, of: slug) { return .saved }
        if queue.jobs.first?.chapter.id == chapter.id { return .loading(queue.progress) }
        return isWaiting(chapter) ? .waiting : .absent
    }

    func isSaved(_ chapter: Chapter, of slug: String) -> Bool { saved[slug]?.contains(chapter.id) ?? false }

    func isWaiting(_ chapter: Chapter) -> Bool { queue.jobs.contains { $0.chapter.id == chapter.id } }

    /// Files are the only truth about downloads, so they are looked through every time a title is opened
    func refresh(_ slug: String) { saved[slug] = ReadingStore.savedChapters(of: slug) }

    // MARK: - Actions

    func add(_ chapters: some Sequence<Chapter>, of slug: String) {
        queue.add(chapters.filter { !$0.isLocked && !isSaved($0, of: slug) && !isWaiting($0) }.map { Job(chapter: $0, slug: slug) })
    }

    func cancel(_ chapter: Chapter) { queue.remove { $0.chapter.id == chapter.id } }

    /// Forgets the title: it is unlinked or removed from the library
    func cancelAll(of slug: String) {
        queue.remove { $0.slug == slug }
        saved[slug] = nil
    }

    func delete(_ chapters: some Sequence<Chapter>, of slug: String) {
        for chapter in chapters { ReadingStore.deleteSaved(chapter.id, of: slug) }
        refresh(slug)
    }

    /// Also those the site has taken out of its list
    func deleteAll(of slug: String) {
        cancelAll(of: slug)
        for id in ReadingStore.savedChapters(of: slug) { ReadingStore.deleteSaved(id, of: slug) }
        refresh(slug)
    }
}
