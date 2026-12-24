//
//  LibraryItem+Watching.swift
//  waywatch
//
//  What the player writes into the library
//
import Foundation
import SwiftData

extension ModelContext {

    /// nil unlinks. The progress and the time stay
    func link(_ item: LibraryItem, toRelease release: Int?) {
        guard release != item.releaseId else { return }
        if let old = item.releaseId { forgetFiles(ofRelease: old) }
        item.releaseId = release
        item.openEpisode = nil
        item.openSecond = 0
        saveNow()
    }

    /// The player goes first: it writes into the work, which may be about to disappear
    func forgetFiles(ofRelease release: Int) {
        Player.shared.close(release)
        // a piece on its way would create the folder again
        EpisodeDownloads.shared.deleteAll(of: release)
        WatchingStore.deleteEverything(of: release)
    }

    func savePlace(_ second: Double, in episode: Episode, of item: LibraryItem) {
        item.openEpisode = episode.id
        item.openSecond = second
        saveNow()
    }

    /// The episode was watched to its end. Returns false when it isn't the first time
    func finish(_ episode: Episode, in episodes: [Episode], of item: LibraryItem) -> Bool {
        // the next one is where to go on from, also when everything is watched again
        let next = episodes.firstIndex(of: episode).flatMap { episodes.dropFirst($0 + 1).first }
        item.openEpisode = next?.id
        item.openSecond = 0
        let unit = item.unit(of: episode, in: episodes)
        let isNew = unit > item.progress
        if isNew { item.progress = unit }
        if let unitCount = item.unitCount, item.progress >= unitCount {
            if item.status != .completed { item.move(to: .completed) }
        } else if item.status != .progress, item.status != .completed {
            item.move(to: .progress)
        }
        saveNow()
        return isNew
    }

    /// Marks by hand: they move the progress but take no time
    func setWatched(_ units: Int, of item: LibraryItem) {
        item.progress = units
        if units > 0, item.status == .planned { item.move(to: .progress) }
        saveNow()
    }
}

extension LibraryItem {

    /// The library counts every work from one, but on the site a second half can go on with
    /// the numbers of the first: 13, 14 and so on
    func unit(of episode: Episode, in episodes: [Episode]) -> Int {
        guard let unitCount, let first = episodes.first?.number, let last = episodes.last?.number,
              first > 1, Int(last) > unitCount else { return Int(episode.number) }
        return Int(episode.number - first) + 1
    }

    func isWatched(_ episode: Episode, in episodes: [Episode]) -> Bool {
        unit(of: episode, in: episodes) <= progress
    }

    /// What the big button plays: the episode left in the middle, or the first one ahead
    func nextEpisode(in episodes: [Episode]) -> (episode: Episode, second: Double)? {
        if let open = episodes.first(where: { $0.id == openEpisode }),
           // the progress can be moved by hand past it, unless everything is being watched again
           status == .completed || !isWatched(open, in: episodes) {
            return (open, openSecond)
        }
        return episodes.first { !isWatched($0, in: episodes) }.map { ($0, 0) }
    }
}
