//
//  TypeFilterBar.swift
//  waywatch
//
//  Switches a screen between all works and a single type
//
import SwiftUI

struct TypeFilterBar: View {

    /// nil is "All"
    @Binding var selection: MediaType?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Waywatch.Space.x2) {
                chip("All", type: nil)
                ForEach(MediaType.allCases) { type in
                    chip(type.pluralTitle, type: type)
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
        let button = Button(title) {
            withAnimation { selection = type }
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
