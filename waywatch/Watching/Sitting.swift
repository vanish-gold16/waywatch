//
//  Sitting.swift
//  waywatch
//
//  What is on now, and what it writes into the library: the place, the progress and the time.
//  Both players report to it
//
import Foundation
import SwiftData

final class Sitting {

    let item: LibraryItem
    /// nil when it is the user's own file, see `Videos`
    let release: ReleaseLink?
    let episodes: [Episode]
    private let context: ModelContext

    private(set) var episode: Episode
    private(set) var second: Double
    /// as the player has measured it
    private var length: Double?
    /// the line where the ending starts is behind
    private var isFinished = false
    /// The user looks at a note, until another episode is on
    private var isVisit: Bool

    /// Ticks come every second, so a longer silence is not watching
    private var clock = ReadingClock(patience: 5)
    /// One for as long as the player is open, however many episodes are watched
    private var session: Session?
    private var finishedCount = 0
    private var savedSeconds = 0.0
    private var savedPlace: Double

    /// Episodes started one after another without anybody touching the player
    private var untouched = 0
    private static let untouchedLimit = 3

    init(_ episode: Episode, at second: Double, in episodes: [Episode], of item: LibraryItem, on release: ReleaseLink?,
         isVisit: Bool = false, context: ModelContext) {
        self.episode = episode
        self.second = second
        self.savedPlace = second
        self.episodes = episodes
        self.item = item
        self.release = release
        self.isVisit = isVisit
        self.context = context
    }

    /// Where the picture comes from: a file on the phone, if there is one
    var video: URL? {
        guard let release else { return item.video(of: episode) }
        let file = WatchingStore.video(of: episode, of: release.id)
        return FileManager.default.fileExists(atPath: file.path) ? file : episode.stream(for: .current)
    }

    /// From files of their own, next to the user's own video
    var subtitles: [URL] { release == nil ? item.subtitles(of: episode) : [] }

    // MARK: - Episodes

    /// The site says it, and for the user's own files the catalog
    func name(of episode: Episode) -> String? { episode.name ?? EpisodeNames.shared.name(of: episode, in: item.media.id) }

    var next: Episode? { episodes.firstIndex(of: episode).flatMap { episodes.dropFirst($0 + 1).first } }
    var previous: Episode? { episodes.firstIndex(of: episode).flatMap { episodes.prefix($0).last } }

    /// The next one, if nothing is missing before it. The user's own files can have gaps, and nobody wants
    /// to be taken over one without asking
    var following: Episode? {
        guard let next, release != nil || item.isDirectly(next, after: episode, in: episodes) else { return nil }
        return next
    }

    /// The ending is on, so it is time to offer the next one
    var isAtEnd: Bool { isFinished && second >= finishLine }

    /// The user has asked for this episode
    func start(_ episode: Episode) {
        untouched = 0
        change(to: episode)
    }

    /// The last one has ended by itself. Stops after a few: whoever fell asleep didn't watch
    /// the whole season
    func startNext() -> Bool {
        guard let following, untouched < Self.untouchedLimit else { return false }
        untouched += 1
        change(to: following)
        return true
    }

    private func change(to episode: Episode) {
        pause()
        self.episode = episode
        // so a button touched by mistake costs nothing
        second = item.place(in: episode)
        savedPlace = second
        length = nil
        isFinished = false
        isVisit = false
    }

    // MARK: - Time

    /// Once a second, and after the slider was moved
    func tick(at second: Double, of length: Double? = nil, isPlaying: Bool) {
        guard second.isFinite else { return }
        self.second = second
        if let length, length.isFinite, length > 0 { self.length = length }
        // while the video is loading nobody watches it
        if isPlaying { clock.touch() } else { clock.pause() }

        // moving the slider there and back doesn't finish an episode
        if !isFinished, isPlaying, second >= finishLine, isMeant {
            isFinished = true
            if context.finish(episode, in: episodes, of: item) { finishedCount += 1 }
            save()
        } else if abs(second - savedPlace) >= 10 || clock.seconds - savedSeconds >= 60 {
            // the app can be stopped at any moment
            save()
        }
    }

    /// Paused, or the player is about to be closed
    func pause() {
        clock.pause()
        save()
    }

    /// Whoever only looks whether a file has its end hasn't watched the whole movie
    private var isMeant: Bool { item.type != .movie || clock.seconds >= 60 }

    /// The ending is not worth staying for, and neither are the last minutes where nobody has marked it
    private var finishLine: Double {
        let length = length ?? episode.seconds ?? .infinity
        if let ending = episode.ending, ending.start > length / 2, ending.start < length { return ending.start }
        // the titles of a movie are longer than those of an episode, but not by as much as the movie is
        return length - min(length * 0.1, 600)
    }

    private func save() {
        if !isFinished, second >= 10, !keepsPlace {
            context.savePlace(second, in: episode, among: episodes, of: item)
            savedPlace = second
        }
        session = context.saveSitting(session, seconds: Int(clock.seconds), units: finishedCount, of: item)
        savedSeconds = clock.seconds
    }

    /// The place to go on from can only go forward from a note
    private var keepsPlace: Bool {
        isVisit && item.openSecond > 0 && (item.openEpisode != episode.id || second < item.openSecond)
    }

    // MARK: - Notes

    /// What is already written about this episode
    var notes: [Note] { item.notes(among: episodes)[episode.id] ?? [] }

    /// The video is about to jump to one of them
    func visitNote() {
        save()
        isVisit = true
    }

    /// The moment that is on now
    var notePlace: NotePlace { NotePlace(episode, second: second.rounded(.down), in: episodes, of: item) }

    var commentPlace: CommentPlace { .episode(episode, in: episodes) }

    // MARK: - Sound of the user's own file

    private static let usualSoundKey = "usualSound"

    /// The one picked for this title, or the language picked last anywhere
    var sounds: [String] {
        [item.soundTrack, UserDefaults.standard.string(forKey: Self.usualSoundKey)].compactMap(\.self)
    }

    /// The name tells this track from the others in the file, the language can be met in any file
    func choose(sound name: String, language: String) {
        guard item.soundTrack != name else { return }
        UserDefaults.standard.set(language, forKey: Self.usualSoundKey)
        item.soundTrack = name
        context.saveNow()
    }

    // MARK: - Translation

    /// The team picked for this title, or the one picked last anywhere
    var translations: [String] {
        [item.translation, UserDefaults.standard.string(forKey: Translation.usualKey)].compactMap(\.self)
    }

    func choose(_ translation: Translation) {
        UserDefaults.standard.set(translation.team, forKey: Translation.usualKey)
        item.translation = translation.team
        context.saveNow()
    }
}
