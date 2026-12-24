//
//  LibraryStatus.swift
//  waywatch
//
//  Where the user is with a work in the library
//
import SwiftUI

/// Raw values are stored in the library, so they must not be renamed
enum LibraryStatus: String, Codable {
    case planned
    case progress
    case completed
    case onHold
    case dropped
    /// Older versions could save this one. It is never offered anymore, but removing
    /// the case would crash on such a library, see `ModelContext.repairStatuses()`
    case notAdded

    /// Statuses the user can choose from
    static let choices: [LibraryStatus] = [.planned, .progress, .completed, .onHold, .dropped]

    /// Name of the status; a book is read and a game is played
    func title(for type: MediaType) -> String {
        switch self {
        case .planned, .notAdded: return "Planned"
        case .completed: return "Completed"
        case .onHold: return "On Hold"
        case .dropped: return "Dropped"
        case .progress:
            switch type {
            case .movie, .show, .anime: return "Watching"
            case .manga, .comic, .book: return "Reading"
            case .game: return "Playing"
            case .album: return "Listening"
            }
        }
    }

    var icon: String {
        switch self {
        case .planned, .notAdded: "bookmark.fill"
        case .progress: "play.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .onHold: "pause.circle.fill"
        case .dropped: "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .planned, .notAdded: Waywatch.Palette.statusPlanned
        case .progress: Waywatch.Palette.statusProgress
        case .completed: Waywatch.Palette.statusCompleted
        case .onHold: Waywatch.Palette.statusOnHold
        case .dropped: Waywatch.Palette.statusDropped
        }
    }
}
