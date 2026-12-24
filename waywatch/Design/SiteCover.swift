//
//  SiteCover.swift
//  waywatch
//
//  Cover of a title in the list of what a site has found. The client of the site brings it:
//  `AsyncImage` would tell the site the name of the app
//
import SwiftUI

struct SiteCover: View {

    let url: URL
    let load: (URL) async throws -> Data

    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .frame(width: 56, height: 84)
            .clipShape(.rect(cornerRadius: Waywatch.Radius.sm))
            .accessibilityHidden(true)
            .task(id: url) {
                // without a cover the names are still enough to choose
                guard let data = try? await load(url) else { return }
                image = UIImage(data: data)
            }
    }
}
