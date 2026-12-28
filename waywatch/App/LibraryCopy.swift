//
//  LibraryCopy.swift
//  waywatch
//
//  A copy of the library, made before a new version of the app opens it for the first time. Only the
//  database: the user's own files stay where they are, and no version touches them by itself
//
import Foundation
import OSLog

enum LibraryCopy {

    /// Goes up with every version that changes the database, or what the app does with the records in it
    private static let version = 2
    private static let key = "libraryVersion"
    /// The old ones take little space, but nobody needs them all
    private static let limit = 3

    private static let folder = URL.applicationSupportDirectory.appending(path: "Library Copies")

    /// Before the database is opened, while nothing writes into it: then its three files belong together
    static func makeIfNeeded(of store: URL) {
        guard UserDefaults.standard.integer(forKey: key) < version else { return }
        do {
            try make(of: store)
            UserDefaults.standard.set(version, forKey: key)
        } catch {
            // the next launch tries again
            Logger(subsystem: "waywatch", category: "library").error("Couldn't copy the library: \(error)")
        }
    }

    private static func make(of store: URL) throws {
        let files = FileManager.default
        // a new app has nothing to lose
        guard files.fileExists(atPath: store.path) else { return }
        let name = Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)",
            timeZone: .current, calendar: .init(identifier: .gregorian)
        ))
        let copy = folder.appending(path: name)
        // a copy under its own name is always whole
        let draft = folder.appending(path: "draft")
        try? files.removeItem(at: draft)
        try files.createDirectory(at: draft, withIntermediateDirectories: true)
        for ending in ["", "-wal", "-shm"] {
            let part = store.deletingLastPathComponent().appending(path: store.lastPathComponent + ending)
            guard files.fileExists(atPath: part.path) else { continue }
            try files.copyItem(at: part, to: draft.appending(path: part.lastPathComponent))
        }
        try files.moveItem(at: draft, to: copy)

        let copies = try files.contentsOfDirectory(atPath: folder.path).sorted()
        for old in copies.dropLast(limit) { try? files.removeItem(at: folder.appending(path: old)) }
    }
}
