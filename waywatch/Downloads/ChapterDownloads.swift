//
//  ChapterDownloads.swift
//  waywatch
//
//  Chapters and issues on the phone and on their way to it
//
import Foundation
import Observation

@Observable
final class ChapterDownloads {

    static let shared = ChapterDownloads()

    struct Job: Codable, Equatable {
        let chapter: Chapter
        let slug: String
        /// nil in a queue saved when there was only MangaLib
        let site: ReadingSite?

        var link: ReadingLink { ReadingLink(site: site ?? .mangaLib, slug: slug) }
    }

    let queue = DownloadQueue<Job>(name: "chapters", title: \.chapter.title) { job, report in
        try await ReadingStore.download(job.chapter, of: job.link, progress: report)
        shared.saved[job.link, default: []].insert(job.chapter.id)
    }

    /// Ids of the chapters on the phone, by title
    private var saved: [ReadingLink: Set<Int>] = [:]

    func status(of chapter: Chapter, of link: ReadingLink) -> DownloadButton.Status {
        if isSaved(chapter, of: link) { return .saved }
        if queue.jobs.first?.chapter.id == chapter.id { return .loading(queue.progress) }
        return isWaiting(chapter) ? .waiting : .absent
    }

    func isSaved(_ chapter: Chapter, of link: ReadingLink) -> Bool { saved[link]?.contains(chapter.id) ?? false }

    func isWaiting(_ chapter: Chapter) -> Bool { queue.jobs.contains { $0.chapter.id == chapter.id } }

    /// Files are the only truth about downloads, so they are looked through every time a title is opened
    func refresh(_ link: ReadingLink) { saved[link] = ReadingStore.savedChapters(of: link) }

    // MARK: - Actions

    func add(_ chapters: some Sequence<Chapter>, of link: ReadingLink) {
        let wanted = chapters.filter { !$0.isLocked && !isSaved($0, of: link) && !isWaiting($0) }
        queue.add(wanted.map { Job(chapter: $0, slug: link.slug, site: link.site) })
    }

    func cancel(_ chapter: Chapter) { queue.remove { $0.chapter.id == chapter.id } }

    /// Forgets the title: it is unlinked or removed from the library
    func cancelAll(of link: ReadingLink) {
        queue.remove { $0.link == link }
        saved[link] = nil
    }

    func delete(_ chapters: some Sequence<Chapter>, of link: ReadingLink) {
        for chapter in chapters { ReadingStore.deleteSaved(chapter.id, of: link) }
        refresh(link)
    }

    /// Also those the site has taken out of its list
    func deleteAll(of link: ReadingLink) {
        cancelAll(of: link)
        for id in ReadingStore.savedChapters(of: link) { ReadingStore.deleteSaved(id, of: link) }
        refresh(link)
    }
}
