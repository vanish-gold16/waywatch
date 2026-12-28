//
//  Comments.swift
//  waywatch
//
//  What the visitors of MangaLib and AnimeLib say about a title, a chapter or an episode. They are read the way
//  the site itself shows them: only when the user opens them, one part after another, and nothing is kept on the
//  phone. Like in Reading, the switch below turns all of it off: with it on, the app is for personal use only
//
import Foundation
import SwiftData

enum Comments {
    static let isEnabled = true
    static let icon = "bubble.left.and.bubble.right"

    /// The two sites have nothing else
    static func isAvailable(for type: MediaType) -> Bool { isEnabled && (type == .manga || type == .anime) }
}

/// What the user wants to read about
enum CommentPlace: Hashable, Identifiable {
    case work
    /// On MangaLib people write under a page. nil when the whole chapter is behind
    case chapter(Chapter, page: Int?)
    /// From any site or a file, together with the list it is in
    case episode(Episode, in: [Episode])

    var id: Self { self }

    var title: String {
        switch self {
        case .work: "Comments"
        case .chapter(let chapter, _): chapter.title
        case .episode(let episode, _): episode.title
        }
    }

    var page: Int? { if case .chapter(_, let page) = self { page } else { nil } }
}

/// The same in the words of the sites
struct CommentTopic: Hashable {
    enum Kind: String {
        case manga, chapter, anime
        case episode = "episodes"
    }

    let kind: Kind
    let id: String

    var site: LibSocial {
        switch kind {
        case .manga, .chapter: .mangaLib
        case .anime, .episode: .animeLib
        }
    }
}

enum CommentOrder: String, CaseIterable, Identifiable {
    case popular = "Popular"
    case newest = "Newest"
    case oldest = "Oldest"

    static let key = "commentOrder"

    var id: Self { self }
}

struct CommentQuestion: Hashable {
    let topic: CommentTopic
    /// Of a chapter; nil asks about all of it
    let page: Int?
    let order: CommentOrder
}

/// The first comment and the whole talk under it
nonisolated struct CommentThread: Identifiable, Sendable {
    let first: Comment
    /// Every one goes after the one it answers
    let replies: [Comment]

    var id: Int { first.id }
}

nonisolated struct Comment: Identifiable, Sendable {
    let id: Int
    let author: String
    let date: Date
    /// Of a chapter
    let page: Int?
    let likes: Int
    let dislikes: Int
    let text: CommentText
    /// 0 for the first one, 1 for an answer to it, and so on
    var depth = 0
    /// Whose answer it is to, when that isn't the first one
    var addressee: String?
}

enum CommentsError: LocalizedError {
    case noTitle, noEpisode

    var errorDescription: String? {
        switch self {
        case .noTitle: "AnimeLib doesn't have this title."
        case .noEpisode: "AnimeLib doesn't have this episode."
        }
    }
}

// MARK: - Finding the place on the site

extension LibraryItem {

    /// Asks the site only when the anime comes from somewhere else and has never been looked for on AnimeLib
    @MainActor func commentTopic(of place: CommentPlace) async throws -> CommentTopic {
        switch place {
        case .chapter(let chapter, _):
            return CommentTopic(kind: .chapter, id: String(chapter.id))
        case .work where type == .manga:
            // "34466--jeonjijeog-dogja-sijeom_"
            return CommentTopic(kind: .manga, id: String((readingSlug ?? "").prefix(while: \.isNumber)))
        case .work:
            return CommentTopic(kind: .anime, id: String(try await animeLibRelease().id))
        case .episode(let episode, let episodes):
            let release = try await animeLibRelease()
            if let same = twin(of: episode, among: episodes, in: WatchingStore.episodes(of: release) ?? []) {
                return CommentTopic(kind: .episode, id: same.id)
            }
            // the saved list can be older than the episode
            guard !WatchingStore.isFresh(release) else { throw CommentsError.noEpisode }
            let fresh = try await release.site.source.episodes(of: release.id)
            try? WatchingStore.save(fresh, of: release)
            guard let same = twin(of: episode, among: episodes, in: fresh) else { throw CommentsError.noEpisode }
            return CommentTopic(kind: .episode, id: same.id)
        }
    }

    @MainActor private func animeLibRelease() async throws -> ReleaseLink {
        if let known = release(on: .animeLib) { return known }
        guard let found = try await Watching.find(self, on: .animeLib) else { throw CommentsError.noTitle }
        modelContext?.remember(found, of: self)
        return found
    }

    /// The same episode in the list of another site
    @MainActor private func twin(of episode: Episode, among episodes: [Episode], in others: [Episode]) -> Episode? {
        if let same = others.first(where: { $0.id == episode.id }) { return same }
        let order = NotePlace(episode, in: episodes, of: self).partOrder
        return others.first { NotePlace($0, in: others, of: self).partOrder == order }
    }
}
