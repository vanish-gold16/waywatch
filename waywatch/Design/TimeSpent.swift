//
//  TimeSpent.swift
//  waywatch
//
//  Seconds from the journal the way they are shown everywhere: "3h 20m"
//
import Foundation

extension Int {
    var timeSpent: String {
        // anything shorter than a minute would read as "0m", as if nothing happened
        if self > 0, self < 60 { return "<1m" }
        return Duration.seconds(self).formatted(
            .units(allowed: [.hours, .minutes], width: .narrow).locale(.interface)
        )
    }
}
