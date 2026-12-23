//
//  PagedReader.swift
//  waywatch
//
//  One page at a time, with zoom. Japanese manga goes from right to left
//
import SwiftUI

struct PagedReader<End: View>: View {

    let pages: [Page]
    let images: PageImages
    let isReversed: Bool
    @Binding var position: Double
    let onTap: () -> Void
    let onMove: () -> Void
    let end: End

    /// index of the page; `pages.count` is the end
    @State private var current: Int

    init(pages: [Page], images: PageImages, isReversed: Bool, position: Binding<Double>,
         onTap: @escaping () -> Void, onMove: @escaping () -> Void, @ViewBuilder end: () -> End) {
        self.pages = pages
        self.images = images
        self.isReversed = isReversed
        _position = position
        self.onTap = onTap
        self.onMove = onMove
        self.end = end()
        let start = Int((position.wrappedValue * Double(pages.count)).rounded())
        _current = State(initialValue: min(start, pages.count - 1))
    }

    var body: some View {
        TabView(selection: $current) {
            // turned around by hand: the right-to-left layout of the system would also mirror the controls
            ForEach(isReversed ? Array((0...pages.count).reversed()) : Array(0...pages.count), id: \.self) { index in
                Group {
                    if index < pages.count {
                        PageView(images: images, page: pages[index], onTap: onTap)
                    } else {
                        end
                            .frame(maxHeight: .infinity)
                            .contentShape(.rect)
                            .onTapGesture(perform: onTap)
                    }
                }
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
        .onChange(of: current) {
            position = Double(current) / Double(pages.count)
            onMove()
        }
        .task(id: current) {
            // the next page is ready by the time it is needed
            guard current + 1 < pages.count else { return }
            _ = try? await images.tiles(of: pages[current + 1])
        }
    }
}

private struct PageView: View {

    let images: PageImages
    let page: Page
    let onTap: () -> Void

    @State private var tiles: [UIImage]?
    @State private var hasFailed = false
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if let tiles {
                ZoomView(tiles: tiles, onTap: onTap)
                    .accessibilityLabel("Page \(page.number)")
            } else if hasFailed {
                Button("Load Page \(page.number) Again", systemImage: "arrow.clockwise") { attempt += 1 }
                    .buttonStyle(.glass)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .task(id: attempt) {
            hasFailed = false
            do {
                tiles = try await images.tiles(of: page)
            } catch {
                if !Task.isCancelled { hasFailed = true }
            }
        }
        .onDisappear { tiles = nil }
    }
}

/// SwiftUI has no zoom that also scrolls, UIKit does
private struct ZoomView: UIViewRepresentable {

    let tiles: [UIImage]
    let onTap: () -> Void

    func makeUIView(context: Context) -> ZoomScrollView { ZoomScrollView(tiles: tiles) }

    func updateUIView(_ view: ZoomScrollView, context: Context) { view.onTap = onTap }
}

private final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {

    var onTap: () -> Void = {}

    private let page = UIView()
    private let size: CGSize
    private var fitted = CGSize.zero

    init(tiles: [UIImage]) {
        size = CGSize(width: tiles.first?.size.width ?? 1, height: tiles.reduce(0) { $0 + $1.size.height })
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 4
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never

        page.frame = CGRect(origin: .zero, size: size)
        var top: CGFloat = 0
        for tile in tiles {
            let view = UIImageView(image: tile)
            view.frame = CGRect(x: 0, y: top, width: size.width, height: tile.size.height)
            page.addSubview(view)
            top += tile.size.height
        }
        addSubview(page)

        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap))
        double.numberOfTapsRequired = 2
        let single = UITapGestureRecognizer(target: self, action: #selector(singleTap))
        single.require(toFail: double)
        addGestureRecognizer(double)
        addGestureRecognizer(single)
    }

    required init?(coder: NSCoder) { fatalError("Made in code only") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != fitted, bounds.width > 0, bounds.height > 0 {
            // first time on screen, or the phone was turned
            fitted = bounds.size
            let fit = min(bounds.width / size.width, bounds.height / size.height)
            minimumZoomScale = fit
            maximumZoomScale = fit * 4
            zoomScale = fit
        }
        center()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }

    /// A page smaller than the screen stays in the middle
    private func center() {
        contentInset = UIEdgeInsets(
            top: max(0, (bounds.height - contentSize.height) / 2),
            left: max(0, (bounds.width - contentSize.width) / 2), bottom: 0, right: 0
        )
    }

    @objc private func singleTap() { onTap() }

    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
        guard zoomScale <= minimumZoomScale * 1.05 else { return setZoomScale(minimumZoomScale, animated: true) }
        let point = gesture.location(in: page)
        let scale = minimumZoomScale * 2.5
        let area = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: point.x - area.width / 2, y: point.y - area.height / 2, width: area.width, height: area.height), animated: true)
    }
}
