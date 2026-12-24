//
//  VideoFacts.swift
//  waywatch
//
//  Looks into a video: whether the phone can play it, how long it is and what it looks like
//
import AVFoundation
import UIKit
import UniformTypeIdentifiers

nonisolated struct VideoFacts: Sendable {

    let seconds: Double
    /// of the picture, as it is shown
    let width: Int
    let height: Int
    /// The picture can be fine while the sound is in a format of a home cinema. A silent video loses nothing
    let isSoundLost: Bool
    /// For a movie that no catalog has a poster of
    let picture: Data?

    var minutes: Int { max(1, Int((seconds / 60).rounded())) }

    /// Only the beginning and the table of contents are read, so the size of the file doesn't matter
    @concurrent
    static func read(_ file: URL) async throws -> VideoFacts {
        let asset = AVURLAsset(url: file)
        let isKnown = UTType(filenameExtension: file.pathExtension).map(AVURLAsset.audiovisualContentTypes.contains) ?? false
        guard isKnown else { throw VideoFileError.format(file.pathExtension.uppercased()) }
        guard let (duration, isProtected) = try? await asset.load(.duration, .hasProtectedContent),
              duration.seconds.isFinite, duration.seconds > 0 else { throw VideoFileError.unreadable }
        guard !isProtected else { throw VideoFileError.protected }

        let pictures = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        guard let picture = pictures.first, try await picture.load(.isDecodable), try await asset.load(.isPlayable) else {
            throw VideoFileError.noPicture
        }
        let (size, turn) = try await picture.load(.naturalSize, .preferredTransform)
        let shown = size.applying(turn)
        let sounds = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        var isSoundLost = !sounds.isEmpty
        for sound in sounds where try await sound.load(.isDecodable) { isSoundLost = false }
        return VideoFacts(seconds: duration.seconds, width: Int(abs(shown.width)), height: Int(abs(shown.height)),
                          isSoundLost: isSoundLost, picture: await Self.picture(of: asset, lasting: duration.seconds))
    }

    /// The cover that came with the file, or a moment from it. The very beginning is often black
    private static func picture(of asset: AVURLAsset, lasting seconds: Double) async -> Data? {
        let covers = AVMetadataItem.metadataItems(from: (try? await asset.load(.commonMetadata)) ?? [], filteredByIdentifier: .commonIdentifierArtwork)
        if let cover = try? await covers.first?.load(.dataValue), UIImage(data: cover) != nil { return cover }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        let moment = CMTime(seconds: seconds * 0.15, preferredTimescale: 600)
        return try? await UIImage(cgImage: generator.image(at: moment).image).jpegData(compressionQuality: 0.85)
    }
}

enum VideoFileError: LocalizedError, LastingError {
    /// "MKV"
    case format(String)
    case noPicture
    case protected
    case unreadable

    var errorDescription: String? {
        switch self {
        case .format(let name): "iPhone can’t play \(name.isEmpty ? "such" : name) files. Turn it into an MP4 and add that."
        case .noPicture: "iPhone can’t show the picture in this file. Turn it into an MP4 with H.264 or HEVC and add that."
        case .protected: "The video is protected against copying, and only the app of the shop it comes from can play it."
        case .unreadable: "The file is damaged or is not a video."
        }
    }
}
