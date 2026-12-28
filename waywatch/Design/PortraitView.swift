//
//  PortraitView.swift
//  waywatch
//
//  Photo of a person in a circle, or the logo of a studio on a white tile
//
import SwiftUI

struct PortraitView: View {

    let person: Person
    let size: CGFloat

    var body: some View {
        Color(.secondarySystemFill)
            .overlay { picture.allowsHitTesting(false) }
            .frame(width: size, height: size)
            .clipShape(person.isStudio ? AnyShape(.rect(cornerRadius: size / 5)) : AnyShape(.circle))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var picture: some View {
        if person.isStudio {
            AsyncImage(url: person.photo) { image in
                // logos are drawn for paper: on a dark screen black letters would be lost
                image.resizable().scaledToFit()
                    .padding(size / 10)
                    .frame(width: size, height: size)
                    .background(.white)
            } placeholder: { placeholder }
        } else {
            Group {
                switch person.source {
                // the sites with books don't hear the name of the app, see `BookCover`
                case .openLibrary, .fantLab, .appleBooks: BookCover(url: person.photo) { placeholder }
                default: AsyncImage(url: person.photo) { $0.resizable().scaledToFill() } placeholder: { placeholder }
                }
            }
            // a photo is taller than the circle, and the face is above its middle: of what
            // doesn't fit, a quarter goes at the top and the rest at the bottom
            .alignmentGuide(.top) { ($0.height - size) / 4 }
            .frame(width: size, height: size, alignment: .top)
        }
    }

    private var placeholder: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.4))
            .foregroundStyle(.tertiary)
            .frame(width: size, height: size)
    }

    private var icon: String {
        switch person.source {
        case .igdb: "building.2.fill"
        // Apple doesn't share the photos of artists, so it is always there
        case .appleMusic: "music.microphone"
        default: "person.fill"
        }
    }
}

#Preview {
    HStack {
        PortraitView(person: Person(sourceId: 1, source: .tmdb, name: "Somebody"), size: 120)
        PortraitView(person: Person(sourceId: 1, source: .igdb, name: "A Studio"), size: 120)
    }
}
