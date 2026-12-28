//
//  Person.swift
//  waywatch
//
//  Somebody who has made a work or played in it, and what else they have made. Games are made by
//  studios, and here a studio is a person too. None of it is kept in the library: the number of
//  a work is enough to ask its source again
//
import Foundation

nonisolated struct Person: Identifiable, Hashable, Sendable {
    /// Id inside the source
    let sourceId: Int
    let source: PeopleDatabase
    let name: String
    /// The logo of a studio
    var photo: URL? = nil
    /// Page on the site of the source, when it can't be made from the id
    var page: URL? = nil

    /// Every source counts from one, so the id looks like "tmdb-287"
    var id: String { "\(source.rawValue)-\(sourceId)" }

    /// Page of the person on the site of the source
    var url: URL? {
        if let page { return page }
        let address: String? = switch source {
        case .tmdb: "https://www.themoviedb.org/person/\(sourceId)"
        case .aniList: "https://anilist.co/staff/\(sourceId)"
        case .igdb, .comicVine: nil
        case .appleMusic: "https://music.apple.com/artist/\(sourceId)"
        case .openLibrary: "https://openlibrary.org/authors/OL\(sourceId)A"
        case .fantLab: "https://fantlab.ru/autor\(sourceId)"
        case .appleBooks: "https://books.apple.com/us/author/id\(sourceId)"
        }
        return address.flatMap { URL(string: $0) }
    }

    /// IGDB doesn't name the people behind a game
    var isStudio: Bool { source == .igdb }
}

/// The sources don't know each other's people: one person can be in several of them, and `WikidataClient`
/// finds them there. On the page of a person their shelves go in this order
nonisolated enum PeopleDatabase: String, CaseIterable, Sendable {
    case tmdb
    case aniList
    case openLibrary
    case fantLab
    case appleBooks
    case comicVine
    case appleMusic
    case igdb

    var title: String {
        switch self {
        case .tmdb: "TMDB"
        case .aniList: "AniList"
        case .igdb: "IGDB"
        case .appleMusic: "Apple Music"
        case .openLibrary: "Open Library"
        case .fantLab: "FantLab"
        case .appleBooks: "Apple Books"
        case .comicVine: "Comic Vine"
        }
    }

    /// Several databases know the same books, and one shelf of them is enough
    var isOfBooks: Bool {
        switch self {
        case .openLibrary, .fantLab, .appleBooks: true
        case .tmdb, .aniList, .igdb, .appleMusic, .comicVine: false
        }
    }
}

/// A person under a work: "David Fincher, Director" or "Brad Pitt, Tyler Durden"
nonisolated struct Credit: Identifiable, Hashable, Sendable {
    let person: Person
    let role: String?

    var id: String { person.id }
}

/// What the screen of a person shows
struct PersonProfile {
    var photo: URL? = nil
    /// "Acting", "Mangaka", "K-Pop"
    var occupation: String? = nil
    /// For a studio the year it was founded
    var born: Int? = nil
    var died: Int? = nil
    var overview: String = ""
    /// One for every type of works, what the person is known for goes first
    var shelves: [Shelf] = []

    struct Shelf: Identifiable {
        let type: MediaType
        /// The best known first
        let works: [PersonWork]

        var id: MediaType { type }
    }

    /// Together with what the other databases know about the same person: the shelves this one doesn't have,
    /// and the face and the years, which Apple Music keeps to itself
    func joined(by others: [(source: PeopleDatabase, profile: PersonProfile)]) -> PersonProfile {
        // the comics of a mangaka are translations of the manga that is here already
        let isMangaka = ([self] + others.map(\.profile)).contains { $0.occupation?.contains("Mangaka") == true }
        return others.reduce(into: self) { whole, other in
            // the photos of the sites with books need loading of their own, see `PortraitView`
            if !other.source.isOfBooks { whole.photo = whole.photo ?? other.profile.photo }
            whole.born = whole.born ?? other.profile.born
            whole.died = whole.died ?? other.profile.died
            whole.overview = whole.overview.nonEmpty ?? other.profile.overview
            for shelf in other.profile.shelves where !whole.shelves.contains(where: { $0.type == shelf.type }) {
                // and what is a comic there doesn't have to be among the books here
                let works = shelf.works.filter { !$0.isComicBook }
                if !works.isEmpty, !(isMangaka && shelf.type == .comic) { whole.shelves.append(.init(type: shelf.type, works: works)) }
            }
        }
    }
}

struct PersonWork: Identifiable {
    let media: Media
    let role: String?
    /// A manga or a comic that a site with books counts by volumes: "One Piece 38"
    var isComicBook = false

    var id: String { media.id }
}

nonisolated extension Sequence {
    /// The sources name a person or a work again for every role in it: "Director", "Script".
    /// Here each comes once, in the place of the first one, with all the roles: "Director, Script"
    func gatheringRoles<ID: Hashable>(by id: (Element) -> ID, role: (Element) -> String?) -> [(first: Element, role: String?)] {
        var places: [ID: Int] = [:]
        var gathered: [(first: Element, roles: [String])] = []
        for element in self {
            let place = places[id(element)] ?? gathered.count
            if place == gathered.count {
                places[id(element)] = place
                gathered.append((element, []))
            }
            if let role = role(element)?.nonEmpty, !gathered[place].roles.contains(role) { gathered[place].roles.append(role) }
        }
        return gathered.map { ($0.first, $0.roles.joined(separator: ", ").nonEmpty) }
    }
}
