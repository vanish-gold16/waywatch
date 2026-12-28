//
//  PortraitView.swift
//  waywatch
//
//  Photo of a person in a circle
//
import SwiftUI

struct PortraitView: View {

    let url: URL?
    let size: CGFloat

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                AsyncImage(url: url) { image in
                    // a photo is taller than the circle, and the face is above its middle: of what
                    // doesn't fit, a quarter goes at the top and the rest at the bottom
                    image.resizable().scaledToFill()
                        .alignmentGuide(.top) { ($0.height - size) / 4 }
                        .frame(width: size, height: size, alignment: .top)
                } placeholder: {
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.4))
                        .foregroundStyle(.tertiary)
                }
                .allowsHitTesting(false)
            }
            .frame(width: size, height: size)
            .clipShape(.circle)
            .accessibilityHidden(true)
    }
}

#Preview {
    PortraitView(url: nil, size: 120)
}
