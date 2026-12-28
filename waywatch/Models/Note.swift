//
//  Note.swift
//  waywatch
//
//  What the user has written about a page, a moment of an episode, or a whole chapter or episode
//
import Foundation
import SwiftData

/// CloudKit takes only models where every property has a default value or is optional
@Model
class Note {
    var text: String = ""
    var createdAt: Date = Date.now

    /// The chapter or the episode: its id on the site or among the user's own files
    var partId: String = ""
    /// "Chapter 5". Kept, because the note has to make sense without the site too. Empty for a movie
    var partTitle: String = ""
    /// Its place among the others, see `NotePlace`
    var partOrder: Double = 0

    /// nil when the note is about the whole chapter
    var page: Int? = nil
    /// The same page in the words of the reader, from 0 to 1
    var position: Double = 0
    /// Of the video; nil when the note is about the whole episode
    var second: Double? = nil

    var item: LibraryItem? = nil

    init(_ text: String, at place: NotePlace) {
        self.text = text
        move(to: place)
    }

    func move(to place: NotePlace) {
        partId = place.partId
        partTitle = place.partTitle
        partOrder = place.partOrder
        page = place.page
        position = place.position
        second = place.second
    }

    /// "Page 3", "12:34"
    var spot: String? { page.map { "Page \($0)" } ?? second?.timecode }

    /// The whole chapter goes before its pages
    fileprivate var order: (Double, Double, Date) { (partOrder, second ?? (page == nil ? -1 : position), createdAt) }
}

/// Where a note is, or is about to be
struct NotePlace: Hashable, Identifiable {
    let partId: String
    let partTitle: String
    let partOrder: Double
    var page: Int? = nil
    var position: Double = 0
    var second: Double? = nil

    var id: Self { self }

    init(_ chapter: Chapter, page: Int? = nil, position: Double = 0) {
        partId = String(chapter.id)
        partTitle = chapter.title
        partOrder = Double(chapter.number) ?? 0
        self.page = page
        self.position = position
    }

    /// Both sites and the user's own files call the same episode differently, but `LibraryItem.unit` is the same
    /// everywhere. Specials have none and go after all the others
    init(_ episode: Episode, second: Double? = nil, in episodes: [Episode], of item: LibraryItem) {
        partId = episode.id
        partTitle = item.type == .movie ? "" : episode.title
        let extra = episode.number.truncatingRemainder(dividingBy: 1)
        partOrder = episode.season == 0 ? 100_000 + episode.number : Double(item.unit(of: episode, in: episodes)) + extra
        self.second = second
    }

    var spot: String? { page.map { "Page \($0)" } ?? second?.timecode }
}

// MARK: - Library operations

extension ModelContext {

    func addNote(_ text: String, at place: NotePlace, to item: LibraryItem) {
        let note = Note(text, at: place)
        insert(note)
        note.item = item
        saveNow()
    }

    func deleteNote(_ note: Note) {
        // the work would keep it in its list until the save
        note.item = nil
        delete(note)
        saveOnceGone()
    }
}

extension LibraryItem {

    /// From the beginning of the work to its end
    var sortedNotes: [Note] { (notes ?? []).sorted { $0.order < $1.order } }

    /// Another translation of a chapter has another id, and then the title tells
    func notes(among chapters: [Chapter]) -> [Chapter.ID: [Note]] {
        guard notes?.isEmpty == false else { return [:] }
        let ids = Dictionary(chapters.map { (String($0.id), $0.id) }) { first, _ in first }
        let titles = Dictionary(chapters.map { ($0.title, $0.id) }) { first, _ in first }
        return group { ids[$0.partId] ?? titles[$0.partTitle] }
    }

    /// The same after the episodes begin to come from another site
    func notes(among episodes: [Episode]) -> [Episode.ID: [Note]] {
        guard notes?.isEmpty == false else { return [:] }
        let ids = Set(episodes.map(\.id))
        let orders = Dictionary(episodes.map { (NotePlace($0, in: episodes, of: self).partOrder, $0.id) }) { first, _ in first }
        return group { ids.contains($0.partId) ? $0.partId : orders[$0.partOrder] }
    }

    /// The chapter of the note, open at its page. nil when the site doesn't have it any more
    func reading(_ note: Note, in chapters: [Chapter]) -> ReadingStart? {
        guard let id = notes(among: chapters).first(where: { $0.value.contains(note) })?.key,
              let chapter = chapters.first(where: { $0.id == id }), !chapter.isLocked else { return nil }
        return ReadingStart(chapters: chapters, chapter: chapter, position: note.position, isVisit: true)
    }

    func episode(of note: Note, in episodes: [Episode]) -> Episode? {
        let id = notes(among: episodes).first { $0.value.contains(note) }?.key
        return episodes.first { $0.id == id }
    }

    private func group<Part: Hashable>(by part: (Note) -> Part?) -> [Part: [Note]] {
        sortedNotes.reduce(into: [:]) { groups, note in
            if let part = part(note) { groups[part, default: []].append(note) }
        }
    }
}
