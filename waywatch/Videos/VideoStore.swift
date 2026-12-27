//
//  VideoStore.swift
//  waywatch
//
//  The user's own movies and episodes, one folder for each work. Nobody can download them again, so they
//  go away only when the user says so. But unlike books they are left out of the backup: one movie is
//  bigger than all the space iCloud gives for free
//
import Foundation

/// One video of the user's own: a movie, or an episode of a show
nonisolated struct VideoPlace: Codable, Hashable {
    /// `Media.id`
    let work: String
    /// `Episode.id`, nil for a movie
    var episode: String? = nil
}

@Observable
final class VideoStore {

    static let shared = VideoStore()

    private static let root = URL.applicationSupportDirectory.appending(path: "Videos")

    /// Goes up with every change: the disk itself tells the screens nothing
    private(set) var version = 0

    /// Nothing about the files is in the library: every device that shares it will have its own
    private static func folder(of work: String) -> URL { root.appending(path: work) }

    private func files(of work: String) -> [URL] {
        _ = version
        let folder = Self.folder(of: work)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.map { folder.appending(path: $0) }
    }

    /// The movie or all the episodes
    func videos(of work: String) -> [URL] {
        files(of: work).filter { $0.pathExtension != Self.picture && $0.pathExtension != Subtitles.ending }
    }

    /// Without an episode it is the only file there is
    func file(of place: VideoPlace) -> URL? { videos(of: place.work).first { Self.isFile($0, of: place) } }

    /// In every language there is. Without an episode all that the work has
    func subtitles(of place: VideoPlace) -> [URL] {
        files(of: place.work)
            .filter { $0.pathExtension == Subtitles.ending && Self.isFile($0, of: place) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func isFile(_ file: URL, of place: VideoPlace) -> Bool {
        place.episode.map { file.lastPathComponent.hasPrefix($0 + " ") } ?? true
    }

    /// A moment from the movie or the show, for one that no catalog has a poster of. A screen asks for an address
    /// only once, so there is none until there is a picture, and the next picture gets another one
    func cover(of work: String) -> URL? { files(of: work).first { $0.pathExtension == Self.picture } }

    private static let picture = "jpg"

    /// The new file is already whole, so the old one can go. An episode gets its number in front of
    /// the name: "S02E05 Fargo.mp4". The subtitles stay, they may be good for the new file too
    func keep(_ file: URL, named name: String, picture: Data?, of place: VideoPlace) throws {
        let folder = Self.folder(of: place.work)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var root = Self.root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)

        delete(videos(of: place.work).filter { Self.isFile($0, of: place) }, of: place)
        try FileManager.default.moveItem(at: file, to: folder.appending(path: Self.name(name, of: place.episode)))
        // a show keeps the one from its first file, or it would look different after every episode
        let cover = cover(of: place.work)
        if let picture, place.episode == nil || cover == nil {
            if let cover { try? FileManager.default.removeItem(at: cover) }
            try? picture.write(to: folder.appending(path: UUID().uuidString).appendingPathExtension(Self.picture))
        }
        version += 1
    }

    /// In place of the one with the same name. The language is in the name of the draft, and goes into this one
    /// as well: "S02E05 Fargo.ru.vtt"
    func keep(subtitles draft: URL, named name: String, of place: VideoPlace) throws {
        // the video may have gone meanwhile
        guard let video = file(of: place) else { return }
        let ending = ".\(Subtitles.language(of: draft))"
        let name = Self.name((name.hasSuffix(ending) ? name : name + ending) + ".\(Subtitles.ending)", of: place.episode)
        let file = video.deletingLastPathComponent().appending(path: name)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.copyItem(at: draft, to: file)
        version += 1
    }

    /// The disk takes no more than 255 letters
    private static func name(_ name: String, of episode: String?) -> String {
        episode.map { "\($0) \(name.suffix(240))" } ?? String(name.suffix(250))
    }

    /// As the file was called when the user has added it
    nonisolated static func ownName(of file: URL) -> String {
        file.lastPathComponent.replacing(/^(?:S\d+)?E\d+\s/, with: "")
    }

    /// The other number has to be free
    func renumber(_ place: VideoPlace, to episode: String) throws {
        guard let file = file(of: place), place.episode != episode else { return }
        Player.shared.closeFile(of: place)
        for file in [file] + subtitles(of: place) {
            let name = Self.name(Self.ownName(of: file), of: episode)
            try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: name))
        }
        version += 1
    }

    /// Files with their subtitles go over to another work, each in place of the one that was there
    func move(_ moves: [(from: VideoPlace, to: VideoPlace)]) throws {
        for (old, new) in moves where old != new {
            guard let file = file(of: old) else { continue }
            Player.shared.closeFile(of: old)
            deleteFiles(of: new)
            let folder = Self.folder(of: new.work)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in [file] + subtitles(of: old) {
                let name = old.episode == nil ? file.lastPathComponent : Self.ownName(of: file)
                try FileManager.default.moveItem(at: file, to: folder.appending(path: Self.name(name, of: new.episode)))
            }
            // the picture is out of this very movie. A show keeps the one it has
            if let picture = cover(of: old.work), new.episode == nil || cover(of: new.work) == nil {
                if let other = cover(of: new.work) { try? FileManager.default.removeItem(at: other) }
                try FileManager.default.copyItem(at: picture, to: folder.appending(path: UUID().uuidString).appendingPathExtension(Self.picture))
            }
        }
        // only what nobody needs is left there: pictures
        for work in Set(moves.map(\.from.work)) where videos(of: work).isEmpty { deleteEverything(of: work) }
        version += 1
    }

    /// Without an episode all of them go, and the subtitles with them. The picture stays, there may be no other
    func deleteFiles(of place: VideoPlace) {
        delete(videos(of: place.work).filter { Self.isFile($0, of: place) } + subtitles(of: place), of: place)
    }

    func delete(subtitles file: URL) {
        try? FileManager.default.removeItem(at: file)
        version += 1
    }

    private func delete(_ unwanted: [URL], of place: VideoPlace) {
        guard !unwanted.isEmpty else { return }
        // the player goes first: it writes into the work, which may be about to disappear
        Player.shared.closeFile(of: place)
        for file in unwanted { try? FileManager.default.removeItem(at: file) }
        version += 1
    }

    func deleteEverything(of work: String) {
        deleteFiles(of: VideoPlace(work: work))
        try? FileManager.default.removeItem(at: Self.folder(of: work))
        version += 1
    }
}
