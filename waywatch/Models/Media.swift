//
//  Media.swift
//  waywatch
//
//  A work as it comes from any of the sources (TMDB, AniList, IGDB, iTunes, Comic Vine,
//  Open Library, FantLab, Apple Books), whether or not it is in the library
//
import Foundation

struct Media: Identifiable, Hashable {
    /// Id inside the source the type belongs to; books have several, see `BookOrigin`
    let sourceId: Int
    let type: MediaType
    let name: String
    /// Artist of an album, publisher of a comic or author of a book; the other sources don't send one
    /// with search results
    var creator: String? = nil
    var poster: URL? = nil
    var overview: String = ""
    var year: Int? = nil
    /// Public rating out of 10, whatever scale the source uses
    var rating: Double? = nil
    var genres: [String] = []
    /// Page on the site of the source, when the source sends one
    var page: URL? = nil

    /// The same number can be a movie in TMDB and a manga in AniList,
    /// so the id looks like "movie-125"
    var id: String { "\(type.rawValue)-\(sourceId)" }
}

extension Media {
    static let samples = [
        Media(sourceId: 550, type: .movie, name: "Fight Club", overview: "My favourite movie", year: 1999, rating: 8.4, genres: ["Drama"]),
        Media(sourceId: 1396, type: .show, name: "Breaking Bad", overview: "Absolute cinema", year: 2008, rating: 8.9, genres: ["Crime", "Drama"]),
        Media(sourceId: 154587, type: .anime, name: "Frieren: Beyond Journey’s End", year: 2023, rating: 9.0, genres: ["Adventure", "Fantasy"]),
        Media(sourceId: 1097861387, type: .album, name: "OK Computer", creator: "Radiohead", year: 1997, genres: ["Alternative"]),
    ]
}
