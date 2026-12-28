//
//  TypeFilterBar.swift
//  waywatch
//
//  Switches a screen between all works and a single type, or the page of a person between the types they have
//
import SwiftUI

struct TypeFilterBar: View {

    /// nil is "All"
    @Binding var selection: MediaType?
    /// Only these types, each with the number of its works, and without "All"
    var counts: [(type: MediaType, works: Int)]?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Waywatch.Space.x2) {
                if let counts {
                    ForEach(counts, id: \.type) { chip("\($0.type.pluralTitle) \($0.works)", type: $0.type) }
                } else {
                    chip("All", type: nil)
                    ForEach(MediaType.allCases) { type in
                        chip(type.pluralTitle, type: type)
                    }
                }
            }
            .padding(.horizontal, Waywatch.Space.x4)
            .padding(.vertical, Waywatch.Space.x2)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: selection)
    }

    @ViewBuilder
    private func chip(_ title: String, type: MediaType?) -> some View {
        let button = Button {
            withAnimation { selection = type }
        } label: {
            // the header of a list would make them grey
            Text(title).foregroundStyle(selection == type ? .white : Color.primary)
        }
        if selection == type {
            button
                .buttonStyle(.glassProminent)
                .accessibilityAddTraits(.isSelected)
        } else {
            button.buttonStyle(.glass)
        }
    }
}

#Preview {
    @Previewable @State var selection: MediaType? = .anime
    TypeFilterBar(selection: $selection)
}
