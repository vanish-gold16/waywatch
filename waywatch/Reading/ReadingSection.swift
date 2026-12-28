//
//  ReadingSection.swift
//  waywatch
//
//  What a site has for a manga or a comic, on the detail screen. The big button there opens the reader
//
import SwiftUI

struct ReadingSection: View {

    let item: LibraryItem
    let site: ReadingSite
    let isMatching: Bool
    let onFind: () -> Void

    var body: some View {
        Section("Read") {
            if let link = item.readingLink {
                NavigationLink {
                    ChaptersView(item: item, link: link)
                } label: {
                    LabeledContent {
                        Text(site.title)
                    } label: {
                        Label("\(site.unit.capitalized)s", systemImage: "list.bullet")
                    }
                }
                CommentsLink(item: item)
            } else {
                FindButton(title: "Find on \(site.title)", isMatching: isMatching, action: onFind)
            }
        }
    }
}
