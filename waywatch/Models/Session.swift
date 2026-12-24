//
//  Session.swift
//  waywatch
//
//  One sitting with a work: an evening with a game, an episode, a few chapters.
//  All the statistics are made of these
//
import Foundation
import SwiftData

/// CloudKit takes only models where every property has a default value or is optional
@Model
class Session {
    var date: Date = Date.now
    var seconds: Int = 0
    /// Episodes or chapters finished in this sitting
    var units: Int = 0
    /// Another round of a work that was already finished, see `LibraryItem.isRepeat(on:)`
    var isRepeat: Bool = false
    var item: LibraryItem? = nil

    init(date: Date = .now, seconds: Int, units: Int = 0) {
        self.date = date
        self.seconds = seconds
        self.units = units
    }
}
