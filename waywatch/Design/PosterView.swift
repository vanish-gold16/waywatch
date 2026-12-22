//
//  PosterView.swift
//  waywatch
//
//  Cover of a work, in the proportions its type has
//
import SwiftUI

struct PosterView: View {

    let media: Media
    let height: CGFloat
    var cornerRadius: CGFloat = Waywatch.Radius.sm

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                AsyncImage(url: media.poster) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: media.type.icon)
                        .font(.system(size: height * 0.2))
                        .foregroundStyle(.tertiary)
                }
                // a wide picture is cut to the frame only for the eye: without this,
                // its hidden part would catch taps meant for the next cover
                .allowsHitTesting(false)
            }
            .frame(width: height * media.type.posterAspect, height: height)
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
    }
}

#Preview {
    HStack {
        ForEach(Media.samples) { PosterView(media: $0, height: 120) }
    }
}
