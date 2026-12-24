//
//  MediaType.swift
//  waywatch
//
//  Every kind of work the app can track
//
import SwiftUI

/// Raw values are stored in the library, so they must not be renamed
enum MediaType: String, Codable, CaseIterable, Identifiable {
    case movie
    case show
    case anime
    case manga
    case game
    case album
    case comic
    case book

    var id: Self { self }

    /// "Movie"
    var title: String {
        switch self {
        case .movie: "Movie"
        case .show: "Show"
        case .anime: "Anime"
        case .manga: "Manga"
        case .game: "Game"
        case .album: "Album"
        case .comic: "Comic"
        case .book: "Book"
        }
    }

    /// "Movies", used for filters and section headers
    var pluralTitle: String {
        switch self {
        case .movie: "Movies"
        case .show: "Shows"
        case .anime: "Anime"
        case .manga: "Manga"
        case .game: "Games"
        case .album: "Albums"
        case .comic: "Comics"
        case .book: "Books"
        }
    }

    var icon: String {
        switch self {
        case .movie: "film"
        case .show: "tv"
        case .anime: "sparkles.tv"
        case .manga: "book"
        case .game: "gamecontroller"
        case .album: "opticaldisc"
        case .comic: "magazine"
        case .book: "text.book.closed"
        }
    }

    /// What progress is counted in: "episode"; nil for works taken as a whole
    var unit: String? {
        switch self {
        case .show, .anime: "episode"
        case .manga: "chapter"
        case .comic: "issue"
        case .book: "page"
        case .movie, .game, .album: nil
        }
    }

    /// Whether the user can bring videos of their own to it
    var hasVideos: Bool { self == .movie || hasEpisodes }

    var hasEpisodes: Bool { self == .show || self == .anime }

    /// Width to height
    var posterAspect: CGFloat {
        switch self {
        case .movie, .show, .anime, .manga, .game, .comic, .book: 2.0 / 3.0
        case .album: 1
        }
    }
}
