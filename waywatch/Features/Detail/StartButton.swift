//
//  StartButton.swift
//  waywatch
//
//  The big button of a work in the library, see `NextStep`
//
import SwiftUI

struct StartButton: View {

    let item: LibraryItem
    let step: NextStep
    /// Between the tap and the answer of a site or of the disk
    let isBusy: Bool
    let perform: () -> Void

    var body: some View {
        if case .caughtUp = step {
            // nothing to press until something new comes out
            Label(title, systemImage: step.icon)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            Button(action: perform) {
                Label {
                    Text(title)
                        .lineLimit(1)
                        // the number at the end is what matters
                        .minimumScaleFactor(0.6)
                } icon: {
                    if isWaiting {
                        // the usual size makes the button higher and moves the whole screen
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: step.icon)
                    }
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .disabled(isWaiting)
            if case .retry = step, let unit = item.type.unit {
                Text("Couldn’t load the \(unit)s")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var title: String { step.title(for: item) }

    private var isWaiting: Bool {
        switch step {
        case .wait, .bring: true
        case .watch, .read, .readBook, .find, .addFiles, .retry, .caughtUp, .listen, .startPlaying, .logTime: isBusy
        }
    }
}
