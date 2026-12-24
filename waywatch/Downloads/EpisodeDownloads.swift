//
//  EpisodeDownloads.swift
//  waywatch
//
//  Episodes on the phone and on their way to it
//
import Foundation
import Observation

@Observable
final class EpisodeDownloads {

    static let shared = EpisodeDownloads()

    struct Job: Codable, Equatable {
        let episode: Episode
        let release: Int
        /// height of the picture
        let quality: Int
    }

    let queue = DownloadQueue<Job>(name: "episodes", title: \.episode.title) { job, report in
        let quality = VideoQuality(rawValue: job.quality) ?? .usual
        try await EpisodeLoader.download(job.episode, of: job.release, quality: quality, report: report)
        shared.saved[job.release, default: []].insert(job.episode.id)
    }

    /// Ids of the episodes on the phone, by release
    private var saved: [Int: Set<String>] = [:]

    func status(of episode: Episode, of release: Int) -> DownloadButton.Status {
        if isSaved(episode, of: release) { return .saved }
        if queue.jobs.first?.episode.id == episode.id { return .loading(queue.progress) }
        return isWaiting(episode) ? .waiting : .absent
    }

    func isSaved(_ episode: Episode, of release: Int) -> Bool { saved[release]?.contains(episode.id) ?? false }

    func isWaiting(_ episode: Episode) -> Bool { queue.jobs.contains { $0.episode.id == episode.id } }

    /// Files are the only truth about downloads, so they are looked through every time a title is opened
    func refresh(_ release: Int) { saved[release] = WatchingStore.savedEpisodes(of: release) }

    // MARK: - Actions

    func add(_ episodes: some Sequence<Episode>, of release: Int) {
        let quality = VideoQuality.current.rawValue
        queue.add(episodes.filter { !isSaved($0, of: release) && !isWaiting($0) }.map { Job(episode: $0, release: release, quality: quality) })
    }

    func cancel(_ episode: Episode, of release: Int) {
        queue.remove { $0.episode.id == episode.id }
        WatchingStore.deleteDraft(of: episode, of: release)
    }

    func delete(_ episodes: some Sequence<Episode>, of release: Int) {
        for episode in episodes { WatchingStore.deleteVideo(of: episode, of: release) }
        refresh(release)
    }

    func deleteAll(of release: Int) {
        queue.remove { $0.release == release }
        WatchingStore.deleteVideos(of: release)
        refresh(release)
    }
}
