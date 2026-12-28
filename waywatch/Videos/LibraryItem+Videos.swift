//
//  LibraryItem+Videos.swift
//  waywatch
//
//  What the user's own movies and episodes write into the library
//
import Foundation
import SwiftData

extension Media {

    /// Known only from the user's file: the catalog has no movies below zero
    var isOwnMovie: Bool { type == .movie && sourceId < 0 }

    /// A new number every time
    static func ownMovie(_ name: String, year: Int?) -> Media {
        Media(sourceId: -.random(in: 1...1_000_000_000_000), type: .movie, name: name, year: year)
    }
}

extension Episode {

    /// A movie is one long episode
    static let movie = Episode(id: "movie", number: 1, name: nil, seconds: nil, note: nil, opening: nil, ending: nil, streams: [:])

    /// Of the user's own files. Anime goes without seasons: there every one is a work by itself
    init(season: Int?, number: Int) {
        let digits = { (number: Int) in number < 10 ? "0\(number)" : "\(number)" }
        self.init(id: (season.map { "S" + digits($0) } ?? "") + "E" + digits(number), number: Double(number), name: nil,
                  seconds: nil, note: nil, opening: nil, ending: nil, streams: [:], season: season)
    }

    /// Out of its id, or of a file that begins with it: "S02E05 Fargo.mp4", see `VideoStore`
    init?(own name: String) {
        guard let match = name.prefixMatch(of: /(?:S(\d+))?E(\d+)(?= |$)/), let number = Int(match.2) else { return nil }
        self.init(season: match.1.flatMap { Int($0) }, number: number)
    }

    /// Specials don't belong to any season and go after all of them
    var order: (Int, Double) { (season == 0 ? .max : season ?? 0, number) }
}

extension MediaLength {

    /// In every season of a show, or in the only one of an anime; empty when the catalog hasn't told yet.
    /// While the work is coming out, a fresh file can be a few episodes ahead of what the library knows
    func episodeCounts(of type: MediaType) -> [Int] {
        var counts = type == .show ? seasons : [units ?? released].compactMap(\.self)
        if units == nil, let last = counts.popLast() { counts.append(last + 3) }
        return counts
    }
}

extension LibraryItem {

    /// The user's own files on this phone: the movie or the episodes
    var videos: [URL] { type.hasVideos ? VideoStore.shared.videos(of: media.id) : [] }

    /// The movie, nil without a file
    var videoURL: URL? { type == .movie ? video(of: .movie) : nil }

    func video(of episode: Episode) -> URL? { VideoStore.shared.file(of: videoPlace(of: episode)) }

    /// Files of the user's own too, next to the video
    func subtitles(of episode: Episode) -> [URL] { VideoStore.shared.subtitles(of: videoPlace(of: episode)) }

    func videoPlace(of episode: Episode) -> VideoPlace {
        VideoPlace(work: media.id, episode: type == .movie ? nil : episode.id)
    }

    /// Those that are in the user's own files, in the order they go
    var ownEpisodes: [Episode] {
        type.hasEpisodes ? videos.compactMap { Episode(own: $0.lastPathComponent) }.sorted { $0.order < $1.order } : []
    }

    var episodeCounts: [Int] {
        MediaLength(units: unitCount, released: releasedCount, seasons: seasonCounts).episodeCounts(of: type)
    }

    /// The progress goes through all the seasons. The catalog doesn't count the specials of season zero
    func unit(of number: Int, inSeason season: Int, among episodes: [Episode]) -> Int {
        guard season > 1 else { return season * number }
        let earlier = seasonCounts.isEmpty
            // without the catalog, a season is as long as the user's files of it
            ? (1..<season).map { season in episodes.last { $0.season == season }.map { Int($0.number) } ?? 0 }
            : Array(seasonCounts.prefix(season - 1))
        return earlier.reduce(number, +)
    }

    /// Whether nothing is missing between the two
    func isDirectly(_ next: Episode, after episode: Episode, in episodes: [Episode]) -> Bool {
        next.season == episode.season
            ? next.number == episode.number + 1
            : unit(of: next, in: episodes) == unit(of: episode, in: episodes) + 1
    }

    /// Finished, wherever it was watched or read, so the next time starts from the beginning. For books there is
    /// `moveBookmark`
    func rewind() {
        guard type != .book else { return }
        forgetPlace()
        openChapter = nil
        openPosition = 0
    }

    private func forgetPlace() {
        openEpisode = nil
        openSecond = 0
    }

    /// Where the files of this record go when they turn out to be of that work
    func ownPlaces(in media: Media) -> [(from: VideoPlace, to: VideoPlace)] {
        videos.compactMap { file in
            guard type == .movie else {
                return Episode(own: file.lastPathComponent).map { (videoPlace(of: $0), VideoPlace(work: media.id, episode: $0.id)) }
            }
            return (videoPlace(of: .movie), VideoPlace(work: media.id, episode: media.type == .movie ? nil : Self.episode(of: file).id))
        }
    }

    /// Of an anime, for a file that was taken for a movie
    static func episode(of file: URL) -> Episode {
        Episode(season: nil, number: VideoName(VideoStore.ownName(of: file)).episode ?? 1)
    }

    /// The place in the file and its sound go where the file goes
    func takePlace(from other: LibraryItem) {
        // an anime can have its place in an episode on a site, and that one stays
        if other.openSecond > 0, type == .movie || ownEpisodes.contains(where: { $0.id == other.openEpisode }) {
            openEpisode = other.openEpisode
            openSecond = other.openSecond
            if status == .planned { move(to: .progress) }
            other.forgetPlace()
        }
        soundTrack = other.soundTrack ?? soundTrack
        other.soundTrack = nil
    }
}

extension ModelContext {

    /// The user's own file, whichever player was on before
    func playFile(_ episode: Episode, at second: Double, in episodes: [Episode], of item: LibraryItem, isVisit: Bool = false) {
        // a picture in picture can still be on
        Player.shared.close()
        Player.shared.open(Sitting(episode, at: second, in: episodes, of: item, on: nil, isVisit: isVisit, context: self))
    }

    /// Every file takes the place of the one that was there. What isn't in the library yet gets there as a plan
    func give(_ files: [(draft: VideoDraft, episode: Episode)], to media: Media) {
        if libraryItem(for: media) == nil { setStatus(.planned, of: media) }
        guard let item = libraryItem(for: media) else { return }
        VideoImports.shared.add(files.map { ($0.draft, item.videoPlace(of: $0.episode)) })
    }

    /// A movie that is known only from its file
    func addOwnMovie(_ draft: VideoDraft, named name: String) -> Media {
        let media = Media.ownMovie(name, year: draft.name.year)
        give([(draft, .movie)], to: media)
        libraryItem(for: media)?.unitMinutes = draft.facts?.minutes
        saveNow()
        return media
    }

    /// The file has turned out to be another episode of the same work
    func renumber(_ old: Episode, to new: Episode, of item: LibraryItem) throws {
        try VideoStore.shared.renumber(item.videoPlace(of: old), to: new.id)
        if item.openEpisode == old.id { item.openEpisode = new.id }
        // they were written while watching this very file
        for note in item.notes ?? [] where note.partId == old.id {
            note.move(to: NotePlace(new, second: note.second, in: item.ownEpisodes, of: item))
        }
        saveNow()
    }

    /// The progress and the journal stay. Without an episode all the files go
    func deleteFiles(of item: LibraryItem, episode: Episode? = nil) {
        if item.type == .book {
            deleteBookFile(of: item)
        } else {
            VideoStore.shared.deleteFiles(of: episode.map(item.videoPlace) ?? VideoPlace(work: item.media.id))
        }
    }
}
