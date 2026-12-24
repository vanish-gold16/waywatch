//
//  PageImages.swift
//  waywatch
//
//  Pictures of one chapter: from the phone when it is there, otherwise from the site.
//
//  A page of a webtoon can be 17 000 pixels high. The graphics chip can't draw such a picture
//  in one piece, so pages are cut into tiles, and only the pages around the current one
//  stay in memory
//
import ImageIO
import UIKit

final class PageImages {

    /// Safe for every device; an ordinary manga page fits into one tile
    nonisolated static let tileHeight = 2048

    let chapter: Chapter
    let link: ReadingLink

    private var loading: [Int: Task<[UIImage], Error>] = [:]
    /// numbers of the pages, the last used at the end
    private var recent: [Int] = []
    private static let keptPages = 5

    init(chapter: Chapter, link: ReadingLink) {
        self.chapter = chapter
        self.link = link
    }

    /// How many tiles a page of this size is cut into
    static func tileCount(of page: Page) -> Int {
        max(1, Int((Double(page.height) / Double(tileHeight)).rounded(.up)))
    }

    func tiles(of page: Page) async throws -> [UIImage] {
        recent.removeAll { $0 == page.number }
        recent.append(page.number)
        while recent.count > Self.keptPages { loading[recent.removeFirst()] = nil }

        // several tiles of a page ask at the same time, and all wait for one download
        let task = loading[page.number] ?? Task {
            let data = try await ReadingStore.image(of: page, in: chapter, of: link)
            return try await Self.cut(data, into: Self.tileCount(of: page))
        }
        loading[page.number] = task
        do {
            return try await task.value
        } catch {
            // the next try has to start from the beginning
            loading[page.number] = nil
            throw error
        }
    }

    @concurrent
    private nonisolated static func cut(_ data: Data, into count: Int) async throws -> [UIImage] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { throw URLError(.cannotDecodeContentData) }
        guard count > 1 else { return [UIImage(cgImage: image)] }

        return try (0..<count).map { index in
            let top = image.height * index / count
            let bottom = image.height * (index + 1) / count
            // a crop alone would keep the whole page in memory, so it is drawn anew
            guard let crop = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: bottom - top)),
                  let context = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw URLError(.cannotDecodeContentData) }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
            guard let tile = context.makeImage() else { throw URLError(.cannotDecodeContentData) }
            return UIImage(cgImage: tile)
        }
    }
}
