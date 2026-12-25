//
//  EpisodeBar.swift
//  waywatch
//
//  The episode that is on, between the buttons for the ones next to it. Both players have it
//
import SwiftUI

struct EpisodeBar: View {

    let sitting: Sitting
    let episode: Episode
    @Binding var isChoosing: Bool
    let onChoose: (Episode) -> Void

    @Environment(\.colorScheme) private var theme

    var body: some View {
        // the buttons stay in their places whatever the episode is called, and at both ends of the list too
        HStack(spacing: Waywatch.Space.x2) {
            step(to: sitting.previous, "Previous Episode", systemImage: "backward.end.fill")
            Button { isChoosing = true } label: {
                HStack {
                    EpisodeTitle(episode: episode, name: sitting.name(of: episode))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                }
            }
            // two lines, so it is as high as the buttons all the same
            .controlSize(.regular)
            // a menu would open a long series at its beginning
            .popover(isPresented: $isChoosing) {
                EpisodeChooser(sitting: sitting, episode: episode) {
                    isChoosing = false
                    if $0 != episode { onChoose($0) }
                }
                .presentationCompactAdaptation(.popover)
                // over a video everything is dark, and a popover would go by the phone
                .preferredColorScheme(theme)
            }
            step(to: sitting.next, "Next Episode", systemImage: "forward.end.fill")
        }
    }

    private func step(to episode: Episode?, _ title: String, systemImage: String) -> some View {
        Button(title, systemImage: systemImage) { if let episode { onChoose(episode) } }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.circle)
            .disabled(episode == nil)
    }
}

/// "S1 E2", and "Half Loop" below it
private struct EpisodeTitle: View {

    let episode: Episode
    let name: String?

    var body: some View {
        VStack(alignment: .leading) {
            Text(episode.title)
                .font(.subheadline.bold())
            if let name {
                Text(name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

/// All the episodes there are, from the one that is on
private struct EpisodeChooser: View {

    let sitting: Sitting
    let episode: Episode
    let onChoose: (Episode) -> Void

    private var hasNames: Bool { sitting.episodes.contains { sitting.name(of: $0) != nil } }

    var body: some View {
        ScrollViewReader { proxy in
            List(sitting.episodes) { other in
                Button { onChoose(other) } label: {
                    HStack {
                        EpisodeTitle(episode: other, name: sitting.name(of: other))
                        Spacer()
                        if other == episode {
                            Image(systemName: "checkmark")
                                .accessibilityLabel("Playing")
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onAppear { proxy.scrollTo(episode.id, anchor: .center) }
        }
        .contentMargins(.vertical, Waywatch.Space.x2, for: .scrollContent)
        // a popover is as big as it is told to be, and a short list doesn't need all of it
        .frame(width: 300, height: min(CGFloat(sitting.episodes.count) * (hasNames ? 66 : 48) + 2 * Waywatch.Space.x2, 400))
    }
}
