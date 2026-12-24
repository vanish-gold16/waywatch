//
//  VideoDraft.swift
//  waywatch
//
//  A video that was picked but not given to any movie yet. Movies are big, so nothing is copied before
//  the user has said what it is: this is only the way to the file and what it tells about itself
//
import Foundation
import UniformTypeIdentifiers

struct VideoDraft: Identifiable {
    let url: URL
    let bookmark: Data
    let size: Int?
    /// nil while the file is still in iCloud
    let facts: VideoFacts?

    var id: URL { url }
    var fileName: String { url.lastPathComponent }
    var name: VideoName { VideoName(fileName) }

    /// MKV is not among the movies the system knows. It can be picked all the same, to hear why it doesn't play
    static let types: [UTType] = [.movie, UTType(filenameExtension: "mkv")].compactMap(\.self)

    init(_ url: URL) async throws {
        let isOutside = url.startAccessingSecurityScopedResource()
        defer { if isOutside { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .ubiquitousItemDownloadingStatusKey])
        let isHere = values.ubiquitousItemDownloadingStatus.map { $0 != .notDownloaded } ?? true
        facts = isHere ? try await VideoFacts.read(url) : nil
        bookmark = try url.bookmarkData()
        size = values.fileSize
        self.url = url
    }

    /// "2h 46m · 1920×804 · 4.2 GB"
    var about: String {
        [facts.map { Int($0.seconds).timeSpent }, facts.map { "\($0.width)×\($0.height)" }, size?.fileSize]
            .compactMap(\.self).joined(separator: " · ")
    }

    func discard() { Inbox.clean(url) }
}
