//
//  SiteLists.swift
//  waywatch
//
//  Episodes and chapters that the sites have for the work on the screen. The big button goes by them
//
import Foundation
import SwiftData

@Observable
final class SiteLists {

    /// nil until the list is here
    private(set) var episodes: [Episode]?
    private(set) var chapters: [Chapter]?
    /// There is no saved list, and the site hasn't answered
    private(set) var hasFailed = false
    /// One more try
    var attempt = 0

    /// The work is being looked for on the sites
    var isMatching = false
    /// Unlinked a moment ago: the match wasn't right after all, and it would only come back
    private(set) var wasLinked = false

    /// What the lists are of. Another one means that they have to be loaded again
    struct Source: Hashable {
        let release: ReleaseLink?
        let link: ReadingLink?
        let attempt: Int
    }

    func source(for item: LibraryItem?) -> Source {
        Source(release: item.flatMap { Watching.isAvailable(for: $0.type) ? $0.release : nil }, link: item?.readingLink, attempt: attempt)
    }

    func load(for item: LibraryItem?) async {
        hasFailed = false
        let source = source(for: item)
        episodes = source.release.flatMap { WatchingStore.episodes(of: $0) }
        chapters = source.link.flatMap { ReadingStore.chapters(of: $0) }
        guard let item else { return }
        if let release = source.release { await loadEpisodes(of: release) }
        if let link = source.link { await loadChapters(of: link, for: item) }
    }

    private func loadEpisodes(of release: ReleaseLink) async {
        guard (episodes ?? []).isEmpty || !WatchingStore.isFresh(release) else { return }
        do {
            let fresh = try await release.site.source.episodes(of: release.id)
            guard !Task.isCancelled else { return }
            episodes = fresh
            try? WatchingStore.save(fresh, of: release)
        } catch {
            fail(isMissing: episodes == nil)
        }
    }

    /// The saved list is enough here while it has something to read, `ChaptersView` brings a fresh one
    private func loadChapters(of link: ReadingLink, for item: LibraryItem) async {
        wasLinked = true
        if let chapters, item.status == .completed || item.nextChapter(in: chapters) != nil { return }
        do {
            let fresh = try await link.site.source.chapters(of: link.slug)
            guard !Task.isCancelled else { return }
            chapters = fresh
            try? ReadingStore.save(fresh, of: link)
        } catch {
            fail(isMissing: chapters == nil)
        }
    }

    private func fail(isMissing: Bool) {
        // the screen is gone, or it already wants another list
        if isMissing, !Task.isCancelled { hasFailed = true }
    }

    /// Most titles are found without questions. Returns false when the user has to look through the list
    func match(_ item: LibraryItem, in context: ModelContext) async -> Bool {
        defer { if !Task.isCancelled { isMatching = false } }
        if ReadingSite(for: item.type) != nil {
            let title = try? await Reading.match(for: item)
            guard !Task.isCancelled else { return true }
            if let title { context.link(item, to: title.slug) }
            return title != nil
        }
        let found = (try? await Watching.findBest(for: item)) ?? []
        guard !Task.isCancelled else { return true }
        // the last one stays on
        for release in found.reversed() { context.watch(item, on: release) }
        return !found.isEmpty
    }
}
