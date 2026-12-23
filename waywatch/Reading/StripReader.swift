//
//  StripReader.swift
//  waywatch
//
//  All pages under one another without gaps, the way webtoons are drawn
//
import SwiftUI

struct StripReader<End: View>: View {

    let images: PageImages
    @Binding var position: Double
    let onTap: () -> Void
    let onMove: () -> Void
    let end: End

    private let tiles: [Tile]
    /// the tile at the top of the screen
    @State private var top: Tile.ID?

    /// A piece of a page, see `PageImages`
    private struct Tile: Identifiable {
        let id: Int
        let page: Page
        let index: Int
        let count: Int
    }

    init(pages: [Page], images: PageImages, position: Binding<Double>,
         onTap: @escaping () -> Void, onMove: @escaping () -> Void, @ViewBuilder end: () -> End) {
        self.images = images
        _position = position
        self.onTap = onTap
        self.onMove = onMove
        self.end = end()

        var tiles: [Tile] = []
        for page in pages {
            let count = PageImages.tileCount(of: page)
            for index in 0..<count { tiles.append(Tile(id: tiles.count, page: page, index: index, count: count)) }
        }
        self.tiles = tiles
        // rounded, because 3 / 7 * 7 is a little less than 3
        let start = Int((position.wrappedValue * Double(tiles.count)).rounded())
        _top = State(initialValue: start > 0 ? min(start, tiles.count - 1) : nil)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(tiles) { tile in
                        TileView(images: images, page: tile.page, index: tile.index)
                            .frame(width: geometry.size.width, height: height(of: tile, width: geometry.size.width))
                    }
                    end.id(tiles.count)
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $top, anchor: .top)
            .scrollIndicators(.hidden)
            .onTapGesture(perform: onTap)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { onMove() }
            }
        }
        .ignoresSafeArea()
        .onChange(of: top) {
            if let top { position = min(Double(top) / Double(tiles.count), 1) }
        }
    }

    /// Known before the picture is loaded, so nothing jumps. Edges fall on whole pixels:
    /// otherwise a thin line shines through between the tiles
    private func height(of tile: Tile, width: CGFloat) -> CGFloat {
        let ratio = tile.page.width > 0 && tile.page.height > 0 ? CGFloat(tile.page.height) / CGFloat(tile.page.width) : 1.5
        let edge = { (index: Int) in (width * ratio * CGFloat(index) / CGFloat(tile.count) * 3).rounded() / 3 }
        return edge(tile.index + 1) - edge(tile.index)
    }
}

private struct TileView: View {

    let images: PageImages
    let page: Page
    let index: Int

    @State private var image: UIImage?
    @State private var hasFailed = false
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .accessibilityLabel("Page \(page.number)")
            } else if hasFailed {
                Button("Load Page \(page.number) Again", systemImage: "arrow.clockwise") { attempt += 1 }
                    .buttonStyle(.glass)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: attempt) {
            hasFailed = false
            do {
                let tiles = try await images.tiles(of: page)
                image = index < tiles.count ? tiles[index] : nil
            } catch {
                if !Task.isCancelled { hasFailed = true }
            }
        }
        // a lazy stack remembers everything it has ever shown
        .onDisappear { image = nil }
    }
}
