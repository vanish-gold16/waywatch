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

    static func load(_ url: URL) async throws -> Data {
        // out of the user's own file
        if url.isFileURL { return try Data(contentsOf: url) }
        let site = url.host() ?? ""
        let guest = guests[site] ?? Guest()
        guests[site] = guest
        return try await guest.send(URLRequest(url: url))
    }
}
