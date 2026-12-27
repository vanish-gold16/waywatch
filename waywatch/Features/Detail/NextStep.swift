//
//  NextStep.swift
//  waywatch
//
//  What the big button on the screen of a work does: goes on from where the user is. When there is nothing
//  to open yet, it is the way to get something
//
import Foundation

enum NextStep {
    /// A movie is one long episode
    case watch(Episode, at: Double, in: [Episode], isOwnFile: Bool)
    case read(ReadingStart)
    case readBook
    /// Which title it is on the sites
    case find
    case addFiles
    /// The file is on its way
    case bring
    /// The list of the site is on its way
    case wait
    case retry
    /// Everything that is out is behind the user, and the work goes on
    case caughtUp
    case listen(URL)
    case startPlaying
    case logTime

    var isFind: Bool { if case .find = self { true } else { false } }
    var isAddFiles: Bool { if case .addFiles = self { true } else { false } }
    var isLogTime: Bool { if case .logTime = self { true } else { false } }

    var icon: String {
        switch self {
        case .watch, .startPlaying: "play.fill"
        case .read, .readBook: "book.fill"
        case .find: "magnifyingglass"
        case .addFiles, .bring: "doc.badge.plus"
        case .wait, .retry: "arrow.clockwise"
        case .caughtUp: "checkmark"
        case .listen: "music.note"
        case .logTime: "clock.badge.checkmark"
        }
    }

    func title(for item: LibraryItem) -> String {
        switch self {
        case .watch(let episode, let second, let episodes, _): item.title(of: episode, at: second, in: episodes)
        case .read(let start): item.title(of: start)
        case .readBook: item.bookTitle
        case .find: ReadingSite(for: item.type).map { "Find on \($0.title)" } ?? "Find Episodes"
        case .addFiles:
            switch item.type {
            case .book: "Add EPUB or PDF"
            case .movie: "Add Video File"
            case .show, .anime, .manga, .comic, .game, .album: "Add Video Files"
            }
        case .bring: "Adding…"
        case .wait: "Loading…"
        case .retry: "Try Again"
        case .caughtUp: "You’re all caught up"
        case .listen: "Listen in Apple Music"
        case .startPlaying: "Start Playing"
        case .logTime: "Log Time"
        }
    }
}

extension LibraryItem {

    /// nil when there is nothing to offer: the work is finished, and there is nothing to open it with
    func nextStep(in lists: SiteLists) -> NextStep? {
        switch type {
        case .movie:
            if videoURL != nil { return .watch(.movie, at: place(in: .movie), in: [.movie], isOwnFile: true) }
            return fileStep
        case .show, .anime: return nextEpisodeStep(in: lists)
        case .manga, .comic: return nextChapterStep(in: lists)
        case .book: return bookURL != nil ? .readBook : status == .completed ? nil : .addFiles
        case .album: return media.sourceURL.map { .listen($0) }
        case .game: return status == .planned ? .startPlaying : status == .completed ? nil : .logTime
        }
    }

    /// Without any file of the user's own
    private var fileStep: NextStep? {
        // the reason is under the button, with a way to try again
        guard VideoImports.shared.failure(of: media.id) == nil else { return nil }
        if !VideoImports.shared.jobs(of: media.id).isEmpty { return .bring }
        return status == .completed ? nil : .addFiles
    }

    private func nextEpisodeStep(in lists: SiteLists) -> NextStep? {
        let own = ownEpisodes
        // nil until the list of the site is here
        var others: [Episode]? = []
        let isLinked = Watching.isAvailable(for: type) ? release != nil : false
        if isLinked { others = lists.episodes }
        // of two alike the user's own goes first: it needs no connection
        let sources = [(episodes: own, isOwn: true), (others ?? [], false)].filter { !$0.episodes.isEmpty }
        let ahead = sources.compactMap { source in
            nextEpisode(in: source.episodes).map { (episode: $0.episode, second: $0.second, source: source) }
        }
        let next = ahead.first { $0.episode.id == openEpisode && ($0.second > 0 || status == .completed) }
            ?? ahead.min { unit(of: $0.episode, in: $0.source.episodes) < unit(of: $1.episode, in: $1.source.episodes) }
        if let next { return .watch(next.episode, at: next.second, in: next.source.episodes, isOwnFile: next.source.isOwn) }

        if others == nil { return lists.hasFailed ? .retry : .wait }
        if status == .completed, let again = sources.min(by: { $0.episodes[0].isBefore($1.episodes[0]) }) {
            return .watch(again.episodes[0], at: 0, in: again.episodes, isOwnFile: again.isOwn)
        }
        if isLinked { return sources.isEmpty ? nil : .caughtUp }
        guard status != .completed else { return fileStep }
        return Watching.isAvailable(for: type) && VideoImports.shared.jobs(of: media.id).isEmpty ? .find : fileStep
    }

    private func nextChapterStep(in lists: SiteLists) -> NextStep? {
        guard Reading.isAvailable(for: type) else { return nil }
        guard readingLink != nil else { return status == .completed ? nil : .find }
        guard let chapters = lists.chapters else { return lists.hasFailed ? .retry : .wait }
        if status == .completed { return repeatedChapter(in: chapters).map { .read($0) } }
        if let next = nextChapter(in: chapters) { return .read(next) }
        // a title with a licence stays on the site without its chapters
        return chapters.contains { !$0.isLocked } ? .caughtUp : nil
    }
}

private extension Episode {
    func isBefore(_ other: Episode) -> Bool { order < other.order }
}

// MARK: - Words

private extension LibraryItem {

    /// "Continue from 1:12:40", "Watch S1 E1"
    func title(of episode: Episode, at second: Double, in episodes: [Episode]) -> String {
        if type == .movie {
            guard second > 0 else { return status == .completed ? "Watch Again" : "Watch" }
            return "Continue from \(Duration.seconds(second).formatted(.time(pattern: second < 3600 ? .minuteSecond : .hourMinuteSecond)))"
        }
        if status == .completed, episode.id != openEpisode, isWatched(episode, in: episodes) { return "Watch Again" }
        return "\(second > 0 || progress > 0 ? "Continue" : "Watch") \(episode.title)"
    }

    func title(of start: ReadingStart) -> String {
        if status == .completed, start.position == 0, start.chapter == start.chapters.first(where: { !$0.isLocked }) { return "Read Again" }
        return "\(start.position > 0 || progress > 0 ? "Continue" : "Read") \(start.chapter.title)"
    }

    var bookTitle: String {
        guard openPosition > 0 else { return status == .completed ? "Read Again" : "Read" }
        guard let unitCount else { return "Continue" }
        return "Continue from Page \(BookProgress(pageCount: unitCount, reached: 0, place: openPosition).page + 1)"
    }
}
