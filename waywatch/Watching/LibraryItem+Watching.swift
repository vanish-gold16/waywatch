//
//  LibraryItem+Watching.swift
//  waywatch
//
//  What the player writes into the library
//
import Foundation
import SwiftData

extension ModelContext {

    /// From now on the episodes come from here. The title on the other site isn't forgotten:
    /// what was downloaded from there is still good
    func watch(_ item: LibraryItem, on release: ReleaseLink) {
        guard release != item.release else { return }
        if let old = item.release(on: release.site), old != release { forgetFiles(of: old) }
        // it is the same episode everywhere, so the place in it is not lost
        let old = item.release.flatMap { WatchingStore.episodes(of: $0) } ?? []
        let new = WatchingStore.episodes(of: release) ?? []
        let unit = old.first { $0.id == item.openEpisode }.map { item.unit(of: $0, in: old) }
        item.openEpisode = new.first { item.unit(of: $0, in: new) == unit }?.id
        if item.openEpisode == nil { item.openSecond = 0 }
        item.setRelease(release.id, on: release.site)
        item.watchingSite = release.site
        saveNow()
    }

    /// Found there, but the episodes go on coming from where they came
    func remember(_ release: ReleaseLink, of item: LibraryItem) {
        item.setRelease(release.id, on: release.site)
        saveNow()
    }

    /// The progress and the time stay. Without this title the episodes come from the other site,
    /// if the work was found there too
    func unlink(_ item: LibraryItem) {
        guard let release = item.release else { return }
        forgetFiles(of: release)
        item.setRelease(nil, on: release.site)
        item.watchingSite = WatchingSite.allCases.first { item.release(on: $0) != nil }
        item.openEpisode = nil
        item.openSecond = 0
        saveNow()
    }

    /// The player goes first: it writes into the work, which may be about to disappear
    func forgetFiles(of release: ReleaseLink) {
        if release.site == .aniLibria {
            Player.shared.close(release)
            // a piece on its way would create the folder again
            EpisodeDownloads.shared.deleteAll(of: release.id)
        }
        WatchingStore.deleteEverything(of: release)
    }

    func savePlace(_ second: Double, in episode: Episode, among episodes: [Episode], of item: LibraryItem) {
        guard !item.keepsPlace(from: episode, in: episodes) else { return }
        item.openEpisode = episode.id
        item.openSecond = second
        saveNow()
    }

    /// The episode was watched to its end. Returns false when it isn't the first time
    func finish(_ episode: Episode, in episodes: [Episode], of item: LibraryItem) -> Bool {
        if item.type == .movie {
            // nothing to count, there is only one
            item.rewind()
            if item.status != .completed { item.move(to: .completed) }
            saveNow()
            return false
        }
        if !item.keepsPlace(from: episode, in: episodes) {
            // the next one is where to go on from, also when everything is watched again
            let next = episodes.firstIndex(of: episode).flatMap { episodes.dropFirst($0 + 1).first }
            item.openEpisode = next?.id
            item.openSecond = 0
        }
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
        // a mark taken off comes here as a smaller number
        if units > item.progress { item.resume() }
        item.progress = units
        if units > 0, item.status == .planned { item.move(to: .progress) }
        saveNow()
    }
}

extension LibraryItem {

    /// The title the episodes come from now
    var release: ReleaseLink? { release(on: watchingSite ?? .aniLibria) }

    func release(on site: WatchingSite) -> ReleaseLink? {
        let id = switch site {
        case .aniLibria: releaseId
        case .animeLib: animeLibId
        }
        return id.map { ReleaseLink(site: site, id: $0) }
    }

    fileprivate func setRelease(_ id: Int?, on site: WatchingSite) {
        switch site {
        case .aniLibria: releaseId = id
        case .animeLib: animeLibId = id
        }
    }

    /// How many episodes a site should have by now. While the work is still coming out, the
    /// newest one is forgiven: translating takes a few days
    var episodesExpected: Int? { releasedCount.map { $0 - 1 } ?? unitCount }

    /// The library counts every work from one, but on the site a second half can go on with
    /// the numbers of the first: 13, 14 and so on. And some works start with an episode zero
    func unit(of episode: Episode, in episodes: [Episode]) -> Int {
        if let season = episode.season { return unit(of: Int(episode.number), inSeason: season, among: episodes) }
        guard let first = episodes.first?.number, let last = episodes.last?.number else { return Int(episode.number) }
        let count = Double(unitCount ?? .max)
        let isShifted = first > 1 && last > count || first < 1 && last < count
        return isShifted ? Int(episode.number - first) + 1 : Int(episode.number)
    }

    func isWatched(_ episode: Episode, in episodes: [Episode]) -> Bool {
        unit(of: episode, in: episodes) <= progress
    }

    /// What the big button plays: the episode left in the middle, or the first one ahead
    func nextEpisode(in episodes: [Episode]) -> (episode: Episode, second: Double)? {
        if let open = episodes.first(where: { $0.id == openEpisode }),
           // the progress can be moved by hand past it, unless everything is being watched again. And one that
           // was only next in turn gives way to a file that has come later and goes before it
           status == .completed || openSecond > 0 && !isWatched(open, in: episodes) {
            return (open, openSecond)
        }
        return episodes.first { !isWatched($0, in: episodes) }.map { ($0, 0) }
    }

    /// An episode left in the middle opens where it was left
    func place(in episode: Episode) -> Double { episode.id == openEpisode ? openSecond : 0 }

    /// There is room for one place only. A new episode left in the middle keeps it while
    /// an old one is being watched again
    fileprivate func keepsPlace(from episode: Episode, in episodes: [Episode]) -> Bool {
        guard status != .completed, isWatched(episode, in: episodes),
              let next = nextEpisode(in: episodes) else { return false }
        return next.second > 0
    }
}
