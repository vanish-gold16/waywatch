//
//  Successors.swift
//  waywatch
//
//  Where a work went that was known only from a file, once it was found in the catalog. Its screen can still be
//  open on another tab, and there it would look like something that was never added, ready to be added once more
//
import Foundation
import Observation

@Observable
final class Successors {

    static let shared = Successors()

    /// By `Media.id`. The screens don't outlive the app, and neither does this
    private var next: [String: Media] = [:]

    func add(_ media: Media, after old: Media) {
        // it can come back under its first name
        next[media.id] = nil
        next[old.id] = media
    }

    subscript(_ media: Media) -> Media? {
        guard var last = next[media.id] else { return nil }
        while let media = next[last.id] { last = media }
        return last
    }
}
