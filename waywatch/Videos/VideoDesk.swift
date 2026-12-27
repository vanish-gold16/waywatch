//
//  VideoDesk.swift
//  waywatch
//
//  A video that no movie has got yet: picked on the Library screen or sent from another app
//
import Foundation

@Observable
final class VideoDesk {

    static let shared = VideoDesk()

    private(set) var isBusy = false
    /// Waits for the user to say what movie it is. The sheet can go away and come back by itself, so only here
    /// it is known that nobody wants the file any more
    var draft: VideoDraft? {
        didSet {
            guard oldValue?.id != draft?.id else { return }
            if !isTaken { oldValue?.discard() }
            isTaken = false
        }
    }
    /// The file is on its way into the library
    @ObservationIgnored var isTaken = false
    var failure: String?

    func bring(_ url: URL) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            do {
                draft = try await VideoDraft(url)
            } catch {
                failure = error.localizedDescription
                Inbox.clean(url)
            }
            isBusy = false
        }
    }
}
