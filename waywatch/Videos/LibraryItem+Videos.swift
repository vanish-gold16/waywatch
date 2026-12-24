//
//  LibraryItem+Videos.swift
//  waywatch
//
//  What the user's own movies write into the library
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
}

extension LibraryItem {

    /// nil without a file on this phone
    var videoURL: URL? { type == .movie ? VideoStore.shared.file(of: media.id) : nil }

    /// Finished, wherever it was watched, so the next time starts from the beginning
    func rewindMovie() {
        guard type == .movie else { return }
        openEpisode = nil
        openSecond = 0
    }

    /// The place in the file and its sound go where the file goes
    fileprivate func takePlace(from other: LibraryItem) {
        if other.openSecond > 0 {
            openEpisode = other.openEpisode
            openSecond = other.openSecond
            if status == .planned { move(to: .progress) }
        }
        soundTrack = other.soundTrack ?? soundTrack
        other.soundTrack = nil
        other.rewindMovie()
    }

    /// The same movie under its name in the catalog
    fileprivate func become(_ media: Media) {
        sourceId = media.sourceId
        name = media.name
        overview = media.overview
        rating = media.rating
        poster = media.poster
        year = media.year
        genres = media.genres
    }

    /// What the user has done with the other one goes on here
    fileprivate func absorb(_ other: LibraryItem) {
        for session in other.sessions ?? [] { session.item = self }
        if marks.isEmpty { marks = other.marks }
        if status == .planned || (other.status == .completed && status != .completed) {
            status = other.status
            finishedAt = other.finishedAt
        }
        startedAt = [startedAt, other.startedAt].compactMap(\.self).min()
        takePlace(from: other)
    }
}

extension ModelContext {

    /// The movie gets the file, in place of the one it had. What isn't in the library yet gets there as a plan
    func give(_ draft: VideoDraft, to media: Media) {
        if libraryItem(for: media) == nil { setStatus(.planned, of: media) }
        VideoImports.shared.add(draft, to: media.id)
    }

    /// A movie that is known only from its file
    func addOwnMovie(_ draft: VideoDraft, named name: String) -> Media {
        let media = Media.ownMovie(name, year: draft.name.year)
        give(draft, to: media)
        libraryItem(for: media)?.unitMinutes = draft.facts?.minutes
        saveNow()
        return media
    }

    /// The user has found the right movie in the catalog. One known only from its file turns into it, with the
    /// journal and the score. From a wrong movie only the file and the place in it go over
    func moveVideo(of item: LibraryItem, to media: Media) throws {
        let old = item.media
        VideoImports.shared.cancel(media.id)
        try VideoStore.shared.move(from: old.id, to: media.id)
        let known = libraryItem(for: media)
        if old.isOwnMovie, let known {
            known.absorb(item)
            removeFromLibrary(old)
        } else if old.isOwnMovie {
            item.become(media)
        } else {
            if known == nil { setStatus(.planned, of: media) }
            libraryItem(for: media)?.takePlace(from: item)
        }
        saveNow()
    }
}
