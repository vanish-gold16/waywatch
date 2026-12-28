//
//  WatchingSection.swift
//  waywatch
//
//  What a site has for an anime, on the detail screen. The big button there opens the player
//
import SwiftUI

struct WatchingSection: View {

    let item: LibraryItem
    let isMatching: Bool
    let onFind: () -> Void

    var body: some View {
        Section("Watch") {
            if let release = item.release {
                NavigationLink {
                    EpisodesView(item: item, release: release)
                } label: {
                    LabeledContent {
                        Text(release.site.title)
                    } label: {
                        Label("Episodes", systemImage: "list.bullet")
                    }
                }
                CommentsLink(item: item)
            } else {
                FindButton(title: "Find Episodes", isMatching: isMatching, action: onFind)
            }
        }
    }
}

/// For a work that isn't linked to its title on a site
struct FindButton: View {

    let title: String
    let isMatching: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: "magnifyingglass")
                if isMatching {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isMatching)
    }
}
