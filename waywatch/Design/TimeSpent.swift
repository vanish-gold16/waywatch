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

extension Double {
    /// A moment of a video: "12:34", "1:12:40"
    var timecode: String {
        Duration.seconds(self).formatted(.time(pattern: self < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}
