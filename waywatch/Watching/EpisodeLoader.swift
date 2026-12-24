//
//  EpisodeLoader.swift
//  waywatch
//
//  Brings an episode piece by piece. The downloader of the system takes many pieces at once,
//  and the site refuses that; one piece a second is fine, and still several times faster
//  than watching
//
import Foundation

enum EpisodeLoader {

    private static let guest = Guest(name: AniLibriaClient.userAgent)
    private static var turn = Turn(every: .seconds(1))

    /// Pieces that are already here are not asked for again, so a download goes on from where
    /// it was stopped. The video takes its place only when it is whole
    static func download(_ episode: Episode, of release: Int, quality: VideoQuality, report: (Double) -> Void) async throws {
        let place = WatchingStore.video(of: episode, of: release)
        guard !FileManager.default.fileExists(atPath: place.path) else { return }
        guard let list = episode.stream(for: quality) else { throw WatchingError.noVideo }
        let draft = try WatchingStore.makeDraft(of: episode, of: release, name: list.deletingPathExtension().lastPathComponent)

        let pieces = try await pieces(in: load(list), at: list)
        var files: [URL] = []
        for (index, piece) in pieces.enumerated() {
            try Task.checkCancellation()
            let file = draft.appending(path: "\(index).ts")
            if !FileManager.default.fileExists(atPath: file.path) {
                try await load(piece).write(to: file, options: .atomic)
            }
            files.append(file)
            report(Double(index + 1) / Double(pieces.count + 1))
        }

        let whole = draft.appending(path: "whole.mp4")
        do {
            try await VideoJoiner.join(files, into: whole)
        } catch let error as TransportStream.Failure {
            // the same pieces would give the same result next time
            try? FileManager.default.removeItem(at: draft)
            throw error
        }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: whole, to: place)
        WatchingStore.deleteDraft(of: episode, of: release)
    }

    private static func load(_ url: URL) async throws -> Data {
        try await Task.sleep(until: turn.take(), clock: .continuous)
        // the pieces are kept in their own place, a second copy in the cache is of no use
        return try await guest.send(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    /// The list is a text: every line that is not a remark is the address of the next piece
    nonisolated static func pieces(in list: Data, at url: URL) throws -> [URL] {
        let lines = String(decoding: list, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard lines.first?.hasPrefix("#EXTM3U") == true else { throw TransportStream.Failure.unknownFormat }
        // a key means that the video is protected, and a protected video is left alone
        let isProtected = lines.contains { $0.hasPrefix("#EXT-X-KEY") && !$0.contains("METHOD=NONE") }
        // another kind of pieces, or a list of lists
        let isOther = lines.contains { $0.hasPrefix("#EXT-X-MAP") || $0.hasPrefix("#EXT-X-STREAM-INF") || $0.hasPrefix("#EXT-X-BYTERANGE") }
        guard !isProtected, !isOther else { throw TransportStream.Failure.unknownFormat }
        let pieces = lines.filter { !$0.hasPrefix("#") }.compactMap { URL(string: String($0), relativeTo: url)?.absoluteURL }
        guard !pieces.isEmpty else { throw TransportStream.Failure.unknownFormat }
        return pieces
    }
}

extension TransportStream.Failure: LastingError {}
extension WatchingError: LastingError {}
