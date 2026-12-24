//
//  Subtitles.swift
//  waywatch
//
//  Subtitles from files of their own. The system player takes them only from inside the video, so it gets
//  a copy that has them as more tracks. The copy shares the disk with the video, so it is ready at once
//
import AVFoundation
import NaturalLanguage
import UniformTypeIdentifiers

nonisolated enum Subtitles {

    static let ending = "vtt"
    static let types = [UTType(filenameExtension: ending)].compactMap(\.self)

    enum Failure: LocalizedError {
        case empty, misfit, noEpisode

        var errorDescription: String? {
            switch self {
            case .empty: "There are no subtitles in this file. It has to be in the WebVTT format."
            case .misfit: "This video can’t take subtitles from another file."
            case .noEpisode: "Its name doesn’t match any episode here. Touch and hold an episode to add it there."
            }
        }
    }

    // MARK: - Adding

    /// The picked file stays where it was
    @concurrent
    static func bring(_ file: URL, to place: VideoPlace) async throws {
        let text = try read(file)
        let folder = VideoImports.workshop
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let draft = folder.appending(path: "\(UUID().uuidString).\(language(of: text)).\(ending)")
        try Data(text.utf8).write(to: draft)
        defer { try? FileManager.default.removeItem(at: draft) }

        guard let video = await VideoStore.shared.file(of: place) else { return }
        // tried at once, so that nobody finds out only when the movie begins
        try FileManager.default.removeItem(at: await join([draft], to: video))
        try await VideoStore.shared.keep(subtitles: draft, named: file.deletingPathExtension().lastPathComponent, of: place)
    }

    /// The format knows one encoding only, but old Russian files are often in the one of Windows
    private static func read(_ file: URL) throws -> String {
        let isOutside = file.startAccessingSecurityScopedResource()
        defer { if isOutside { file.stopAccessingSecurityScopedResource() } }
        // the coordinator waits for a file that is still in iCloud
        var failure: NSError?
        var content = Result<Data, any Error> { throw Failure.empty }
        NSFileCoordinator().coordinate(readingItemAt: file, error: &failure) { url in
            content = Result { try Data(contentsOf: url) }
        }
        if let failure { throw failure }
        let data = try content.get()
        let isWide = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: isWide ? .utf16 : .windowsCP1251) else {
            throw Failure.empty
        }
        return text
    }

    // MARK: - Language

    /// Out of the name, where it is kept: "Dune.ru.vtt"
    static func language(of file: URL) -> String { file.deletingPathExtension().pathExtension }

    /// "Russian"
    @MainActor
    static func languageName(of tag: String) -> String { Locale.interface.localizedString(forIdentifier: tag) ?? tag }

    /// "ru", or "und" when it can't be told
    private static func language(of text: String) -> String {
        let words = text.split(whereSeparator: \.isNewline)
            .filter { !$0.contains("-->") }
            .joined(separator: "\n")
            .replacing(/<[^>]*>/, with: "")
        return NLLanguageRecognizer.dominantLanguage(for: words)?.rawValue ?? NLLanguage.undetermined.rawValue
    }

    // MARK: - Playing

    // without it the system refuses to put two files together
    private static let options = [AVURLAssetPreferPreciseDurationAndTimingKey: true]

    /// The video itself isn't touched. Whoever asks for the copy deletes it
    @concurrent
    static func join(_ files: [URL], to video: URL) async throws -> URL {
        let folder = VideoImports.workshop
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: "\(UUID().uuidString).\(video.pathExtension)")
        guard clonefile(video.path, copy.path, 0) == 0 else { throw CocoaError(.fileWriteUnknown) }
        do {
            let movie = try AVMutableMovie(url: copy, options: options, error: ())
            movie.defaultMediaDataStorage = AVMediaDataStorage(url: copy)
            let whole = CMTimeRange(start: .zero, duration: try await movie.load(.duration))
            // only tracks of one group can be picked instead of each other, and those the video already has are in one
            let group = movie.tracks.first { $0.hasMediaCharacteristic(.legible) && $0.alternateGroupID != 0 }?.alternateGroupID
                ?? (movie.tracks.map(\.alternateGroupID).max() ?? 0) + 1
            for file in files {
                let source = AVURLAsset(url: file, options: options)
                guard let lines = try? await source.loadTracks(withMediaType: .text).first else { throw Failure.empty }
                // another format opens too, but nothing is ever said in it
                let range = try await lines.load(.timeRange).intersection(whole)
                guard range.duration > .zero else { throw Failure.empty }
                guard let track = movie.addMutableTrack(withMediaType: .text, copySettingsFrom: lines) else { throw Failure.misfit }
                try track.insertTimeRange(range, of: lines, at: range.start, copySampleData: true)
                track.alternateGroupID = group
                track.extendedLanguageTag = language(of: file)
            }
            try movie.writeHeader(to: copy, fileType: video.pathExtension.lowercased() == "mov" ? .mov : .mp4,
                                  options: .addMovieHeaderToDestination)
            return copy
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error is Failure ? error : Failure.misfit
        }
    }
}

// MARK: - Which episode

extension Subtitles {

    /// The one whose file is called the same, or the only one with this number
    static func episode(for fileName: String, among episodes: [(episode: Episode, fileName: String)]) -> Episode? {
        let name = URL(filePath: fileName).deletingPathExtension().lastPathComponent
        let namesake = episodes.first { episode in
            let video = URL(filePath: episode.fileName).deletingPathExtension().lastPathComponent
            // "Fargo.S01E01.ru" goes with "Fargo.S01E01", but "10" doesn't with "1"
            guard name.hasPrefix(video) else { return false }
            return name.dropFirst(video.count).first.map { !$0.isLetter && !$0.isNumber } ?? true
        }
        if let namesake { return namesake.episode }
        let told = VideoName(fileName, isEpisode: true)
        guard let number = told.episode else { return nil }
        let found = episodes.map(\.episode).filter { episode in
            Int(episode.number) == number && (told.season == nil || episode.season == nil || told.season == episode.season)
        }
        return found.count == 1 ? found[0] : nil
    }
}
