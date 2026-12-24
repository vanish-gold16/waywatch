//
//  BookCover.swift
//  waywatch
//
//  Cover of a book. `AsyncImage` would tell the catalog the name of the app
//
import SwiftUI

struct BookCover<Placeholder: View>: View {

    let url: URL?
    @ViewBuilder let placeholder: Placeholder

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .task(id: source) {
            guard let url else { return image = nil }
            if let data = try? await BookCovers.load(url) { image = UIImage(data: data) }
        }
    }

    /// Another file of the same book brings another picture to the same address
    private var source: String {
        "\(url?.absoluteString ?? "") \(url?.isFileURL == true ? BookStore.shared.version : 0)"
    }
}

private enum BookCovers {
    /// By the site: one that asks to slow down doesn't stop the others
    private static var guests: [String: Guest] = [:]

    /// Open Library keeps its pictures in an archive, two more addresses away. The system doesn't remember the end
    /// of such a journey, and every screen would wait for some seconds again. The common cache is of no use here:
    /// it is small, and the posters of one launch push everything else out of it
    private static let cache = URLCache(memoryCapacity: 10_000_000, diskCapacity: 100_000_000,
                                        directory: .cachesDirectory.appending(path: "Covers"))

    static func load(_ url: URL) async throws -> Data {
        // out of the user's own file
        if url.isFileURL { return try Data(contentsOf: url) }
        let request = URLRequest(url: url)
        if let kept = cache.cachedResponse(for: request) { return kept.data }
        let site = url.host() ?? ""
        let guest = guests[site] ?? Guest()
        guests[site] = guest
        let data = try await guest.send(request)
        if let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) {
            cache.storeCachedResponse(CachedURLResponse(response: answer, data: data), for: request)
        }
        return data
    }
}
