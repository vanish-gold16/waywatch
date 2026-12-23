//
//  ReadingClock.swift
//  waywatch
//
//  Counts only the time when somebody is really reading. The reader reports every
//  sign of life, a scroll or a new page, and a long silence is not counted
//
import Foundation

struct ReadingClock {

    /// A phone left open on a page stops counting after this
    static let patience: TimeInterval = 180

    private(set) var seconds: TimeInterval = 0
    private var last: Date?

    /// Something has moved
    mutating func touch(at now: Date = .now) {
        // the clock of the phone can be moved back in the meantime
        if let last { seconds += min(max(0, now.timeIntervalSince(last)), Self.patience) }
        last = now
    }

    /// The app went away or the reader was closed
    mutating func pause(at now: Date = .now) {
        guard last != nil else { return }
        touch(at: now)
        last = nil
    }
}
