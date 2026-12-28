//
//  EpisodeRow.swift
//  waywatch
//
//  An episode in a list, from a site or from the user's own files: how far the user is in it
//  and whether it is behind
//
import SwiftData
import SwiftUI

struct EpisodeRow: View {

    let episode: Episode
    /// The whole list, for the numbers
    let episodes: [Episode]
    let item: LibraryItem
    let title: String
    /// "24m · Filler"
    let about: String
    var hasSubtitles = false
    var hasNotes = false

    var body: some View {
        let isWatched = item.isWatched(episode, in: episodes)
        HStack {
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(isWatched ? .secondary : .primary)
                if !about.isEmpty {
                    Text(about)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if episode.id == item.openEpisode, item.openSecond > 0,
                   let seconds = episode.seconds ?? item.unitMinutes.map({ Double($0 * 60) }) {
                    ProgressView(value: min(item.openSecond, seconds), total: seconds)
                }
            }
            Spacer()
            if hasSubtitles {
                Image(systemName: "captions.bubble")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Subtitles")
            }
            if hasNotes { NoteMark() }
            // specials are never counted, so nobody knows about them
            if isWatched, episode.season != 0 {
                Image(systemName: "checkmark")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Watched")
            }
        }
        .contentShape(.rect)
    }
}

/// The progress is one number, so a mark always covers everything before it as well
struct EpisodeMarks: View {

    let episode: Episode
    let episodes: [Episode]
    let item: LibraryItem

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let unit = item.unit(of: episode, in: episodes)
        if episode.season == 0 {
            EmptyView()
        } else if item.isWatched(episode, in: episodes) {
            Button("Mark as Unwatched from Here", systemImage: "circle") {
                modelContext.setWatched(max(0, unit - 1), of: item)
            }
        } else {
            Button("Mark as Watched up to Here", systemImage: "checkmark.circle") {
                modelContext.setWatched(unit, of: item)
            }
        }
    }
}
