//
//  VideoStore.swift
//  waywatch
//
//  The user's own movies, one folder for each. Nobody can download them again, so they go away only when
//  the user says so. But unlike books they are left out of the backup: one movie is bigger than all
//  the space iCloud gives for free
//
import Foundation

@Observable
final class VideoStore {

    static let shared = VideoStore()

    private static let root = URL.applicationSupportDirectory.appending(path: "Videos")

    /// Goes up with every change: the disk itself tells the screens nothing
    private(set) var version = 0

    /// By `Media.id`, and not in the library: every device that shares it will have files of its own
    private static func folder(of work: String) -> URL { root.appending(path: work) }

    private func files(of work: String) -> [URL] {
        _ = version
        let folder = Self.folder(of: work)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.map { folder.appending(path: $0) }
    }

    func file(of work: String) -> URL? { files(of: work).first { $0.pathExtension != Self.picture } }

    /// A moment from the video, for a movie that no catalog has a poster of. A screen asks for an address
    /// only once, so there is none until there is a picture, and the next picture gets another one
    func cover(of work: String) -> URL? { files(of: work).first { $0.pathExtension == Self.picture } }

    private static let picture = "jpg"

    /// The new file is already whole, so the old one can go
    func keep(_ file: URL, named name: String, picture: Data?, of work: String) throws {
        let folder = Self.folder(of: work)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var root = Self.root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)

        deleteFile(of: work)
        try FileManager.default.moveItem(at: file, to: folder.appending(path: name))
        if let picture {
            if let cover = cover(of: work) { try? FileManager.default.removeItem(at: cover) }
            try? picture.write(to: folder.appending(path: UUID().uuidString).appendingPathExtension(Self.picture))
        }
        version += 1
    }

    /// The file belongs to another work from now on, in place of the one it had
    func move(from old: String, to new: String) throws {
        guard old != new, file(of: old) != nil else { return }
        Player.shared.closeFile(of: old)
        deleteEverything(of: new)
        try FileManager.default.moveItem(at: Self.folder(of: old), to: Self.folder(of: new))
        version += 1
    }

    /// The picture stays, there may be no other
    func deleteFile(of work: String) {
        guard let file = file(of: work) else { return }
        // the player goes first: it writes into the work, which may be about to disappear
        Player.shared.closeFile(of: work)
        try? FileManager.default.removeItem(at: file)
        version += 1
    }

    func deleteEverything(of work: String) {
        deleteFile(of: work)
        try? FileManager.default.removeItem(at: Self.folder(of: work))
        version += 1
    }
}
