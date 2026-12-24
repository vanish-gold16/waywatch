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
        .task(id: url) {
            guard let url, let data = try? await BookCovers.load(url) else { return }
            image = UIImage(data: data)
        }
    }
}

private enum BookCovers {
    /// By the site: one that asks to slow down doesn't stop the others
    private static var guests: [String: Guest] = [:]

    static func load(_ url: URL) async throws -> Data {
        let site = url.host() ?? ""
        let guest = guests[site] ?? Guest()
        guests[site] = guest
        return try await guest.send(URLRequest(url: url))
    }
}
