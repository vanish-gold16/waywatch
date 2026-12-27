//
//  LibraryItem+Journal.swift
//  waywatch
//
//  Hands the library over to `Journal`: what was logged, and what was only marked as watched
//
import Foundation

extension Journal {
    init(items: [LibraryItem]) {
        self.init(entries: items.flatMap { $0.logged + $0.unlogged })
    }
}

extension LibraryItem {

    var logged: [Journal.Entry] {
        let workId = media.id
        return (sessions ?? []).map {
            Journal.Entry(date: $0.date, seconds: $0.seconds, units: $0.units, type: type, workId: workId,
                          isRepeat: $0.isRepeat)
        }
    }

    /// Told at the moment of logging: later the dates can be corrected, and an evening
    /// from the first round could end up after the day of finishing.
    /// On the day itself it is still the first round, only written down late
    func isRepeat(on date: Date) -> Bool {
        guard status == .completed else { return false }
        guard let finishedAt else { return true }
        return date > finishedAt && !Calendar.current.isDate(date, inSameDayAs: finishedAt)
    }

    /// Watched according to the status and the progress, but missing from the sessions
    var unlogged: [Journal.Entry] {
        let isFinished = status == .completed
        let units = type.unit == nil ? nil : max(progress, isFinished ? unitCount ?? 0 : 0)
        guard isFinished || (units ?? 0) > 0 else { return [] }
        return Journal.Work(
            id: media.id, type: type, units: units, unitSeconds: (unitMinutes ?? 0) * 60,
            startedAt: startedAt, finishedAt: isFinished ? finishedAt : nil, sessions: logged
        ).unlogged()
    }

    var secondsSpent: Int { (logged + unlogged).reduce(0) { $0 + $1.seconds } }

    var hasSessions: Bool { sessions?.isEmpty == false }

    /// When the user was last busy with the work. A sitting counts by its beginning: one logged by hand gets
    /// the moment of logging for it, and would end in the future
    var lastActiveAt: Date {
        let dates = (sessions ?? []).map(\.date) + [startedAt, resumedAt].compactMap(\.self)
        return dates.max() ?? addedAt
    }
}

extension LibraryItem {
    /// Manga, comics and books have no minutes and a game has no length at all, so nobody is asked about them.
    /// A work that is still coming out is asked about once a week
    var needsLength: Bool {
        let isKnown = switch type {
        case .game: true
        case .manga, .comic, .book: unitCount != nil
        // the length of the user's file only stands in until the catalog has been asked
        case .movie: media.isOwnMovie || unitMinutes != nil && lengthCheckedAt != nil
        case .album: unitMinutes != nil
        case .show: unitMinutes != nil && unitCount != nil && releasedCount == nil && !seasonCounts.isEmpty
        case .anime: unitMinutes != nil && unitCount != nil && releasedCount == nil
        }
        guard !isKnown else { return false }
        return lengthCheckedAt.map { $0.distance(to: .now) > 7 * 24 * 3600 } ?? true
    }
}
