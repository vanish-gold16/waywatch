//
//  MediaRow.swift
//  waywatch
//
//  A work in a list: cover, name and one line about it
//
import SwiftUI

struct MediaRow: View {

    let media: Media
    /// What the person whose works are listed did in this one
    var role: String? = nil

    var body: some View {
        HStack(spacing: Waywatch.Space.x3) {
            PosterView(media: media, height: media.type.posterAspect == 1 ? 56 : 84)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(media.name)
                    .font(.headline)
                    .lineLimit(2)
                if let role {
                    Text(role)
                        .font(.subheadline)
                        .lineLimit(1)
                }
                MediaMeta(media: media)
            }
        }
    }
}

/// "Movie · 2021 · ★ 7.8", "Album · Radiohead · 1997" or "Book · 1956 · Albert Camus · ★ 7.4"
struct MediaMeta: View {

    let media: Media

    var body: some View {
        HStack(spacing: Waywatch.Space.x1) {
            Text(facts.joined(separator: " · "))
                .lineLimit(1)
            if let rating = media.rating {
                Text("·")
                Image(systemName: "star.fill")
                    .imageScale(.small)
                    .foregroundStyle(Waywatch.Palette.rating)
                Text(rating, format: .publicRating)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private var facts: [String] {
        let year = media.year.map(String.init)
        // Runs of one comic have the same name and differ by the year, so it must not be cut off,
        // and an author's name is long enough to push it out
        let order = media.type == .comic || media.type == .book ? [year, media.creator] : [media.creator, year]
        return [media.type.title] + order.compactMap(\.self)
    }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
    /// Public rating out of 10: "7.8"
    static var publicRating: Self { .number.precision(.fractionLength(1)).locale(.interface) }
    /// The user's score out of 100: "73"
    static var score: Self { .number.precision(.fractionLength(0)).locale(.interface) }
}

#Preview {
    List(Media.samples) { MediaRow(media: $0) }
}
