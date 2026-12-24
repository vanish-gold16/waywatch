//
//  DownloadButton.swift
//  waywatch
//
//  The state of one chapter or episode on the phone, and what can be done about it
//
import SwiftUI

struct DownloadButton: View {

    enum Status {
        case absent, waiting, loading(Double), saved
    }

    let status: Status
    let download: () -> Void
    let cancel: () -> Void
    let delete: () -> Void

    var body: some View {
        Group {
            switch status {
            case .absent:
                Button(action: download) { Image(systemName: "arrow.down.circle") }
                    .accessibilityLabel("Download")
            case .waiting:
                Button(action: cancel) { Image(systemName: "clock") }
                    .accessibilityLabel("Cancel Download")
            case .loading(let part):
                Button(action: cancel) {
                    Gauge(value: part) {}
                        .gaugeStyle(.accessoryCircularCapacity)
                        .scaleEffect(0.42)
                        .frame(width: 24, height: 24)
                        .tint(.accentColor)
                }
                .accessibilityLabel("Cancel Download")
            case .saved:
                Menu {
                    Button("Delete Download", systemImage: "trash", role: .destructive, action: delete)
                } label: {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.tint)
                }
                .accessibilityLabel("Downloaded")
            }
        }
        .font(.title3)
        .foregroundStyle(.secondary)
        .buttonStyle(.borderless)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }
}

/// Why the queue has stopped, above the list it belongs to
struct DownloadFailure<Job: Codable & Equatable>: View {

    let queue: DownloadQueue<Job>

    var body: some View {
        if let problem = queue.failure {
            HStack {
                Label(problem, systemImage: "exclamationmark.arrow.circlepath")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !queue.jobs.isEmpty {
                    Spacer()
                    Button("Try Again") { queue.start() }
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}

extension Int {
    /// "1.2 GB"
    var fileSize: String { formatted(.byteCount(style: .file).locale(.interface)) }
}
