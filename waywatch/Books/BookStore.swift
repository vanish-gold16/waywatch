//
//  BookStore.swift
//  waywatch
//
//  The user's own files, one folder per book. Nobody can download them again, so unlike chapters
//  and episodes they stay in the backup of the phone, and go away only when the user says so
//
import Foundation
import UniformTypeIdentifiers

@Observable
final class BookStore {

    static let shared = BookStore()

    private static let root = URL.applicationSupportDirectory.appending(path: "Books")

    /// Goes up with every change: the disk itself tells the screens nothing
    private(set) var version = 0

    /// By the number of the book. The library remembers nothing about its file, because every device
    /// that shares the library will have files of its own
    private static func folder(of sourceId: Int) -> URL { root.appending(path: String(sourceId)) }

    /// Taken out of the file, for a book that no catalog has a picture of
    static func cover(in folder: URL) -> URL { folder.appending(path: "cover.jpg") }

    /// Whether there is a picture under this address is found out only by loading it
    static func cover(of sourceId: Int) -> URL { cover(in: folder(of: sourceId)) }

    func file(of sourceId: Int) -> URL? {
        _ = version
        let folder = Self.folder(of: sourceId)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.first { BookDraft.type(of: $0) != nil }.map { folder.appending(path: $0) }
    }

    /// The new file takes the place of the old one in one step, so a failure leaves the book as it was
    func keep(_ draft: BookDraft, of sourceId: Int) throws {
        let folder = Self.folder(of: sourceId), files = FileManager.default
        if files.fileExists(atPath: folder.path) {
            // the second file of a book may come without a picture
            try? files.copyItem(at: Self.cover(in: folder), to: Self.cover(in: draft.folder))
            _ = try files.replaceItemAt(folder, withItemAt: draft.folder, options: .usingNewMetadataOnly)
        } else {
            try files.createDirectory(at: Self.root, withIntermediateDirectories: true)
            try files.moveItem(at: draft.folder, to: folder)
        }
        version += 1
    }

    /// The file belongs to another book from now on, in place of the one it had
    func move(from old: Int, to new: Int) throws {
        guard old != new, file(of: old) != nil else { return }
        let from = Self.folder(of: old), to = Self.folder(of: new), files = FileManager.default
        if files.fileExists(atPath: to.path) {
            try? files.copyItem(at: Self.cover(in: to), to: Self.cover(in: from))
            _ = try files.replaceItemAt(to, withItemAt: from, options: .usingNewMetadataOnly)
        } else {
            try files.moveItem(at: from, to: to)
        }
        version += 1
    }

    /// The cover stays, there may be no other
    func deleteFile(of sourceId: Int) {
        if let file = file(of: sourceId) { try? FileManager.default.removeItem(at: file) }
        version += 1
    }

    /// The book leaves the library
    func deleteEverything(of sourceId: Int) {
        try? FileManager.default.removeItem(at: Self.folder(of: sourceId))
        version += 1
    }
}
