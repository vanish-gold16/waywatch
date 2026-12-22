//
//  StatusMenu.swift
//  waywatch
//
//  Adds a work to the library and changes its status, wherever it is shown
//
import SwiftData
import SwiftUI

struct StatusMenu<Label: View>: View {

    @Environment(\.modelContext) private var modelContext

    let media: Media
    /// nil when the work isn't in the library
    let status: LibraryStatus?
    @ViewBuilder let label: Label

    var body: some View {
        Menu {
            Picker("Status", selection: selection) {
                ForEach(LibraryStatus.choices, id: \.self) { status in
                    SwiftUI.Label(status.title(for: media.type), systemImage: status.icon)
                        .tag(LibraryStatus?.some(status))
                }
            }
        } label: {
            label
        }
        .sensoryFeedback(.success, trigger: status)
    }

    private var selection: Binding<LibraryStatus?> {
        Binding {
            status
        } set: { newStatus in
            if let newStatus { modelContext.setStatus(newStatus, of: media) }
        }
    }
}
