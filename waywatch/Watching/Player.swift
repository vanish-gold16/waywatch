//
//  Player.swift
//  waywatch
//
//  The system video player, for the sites that give the videos themselves.
//  It outlives the screen it was opened from: a picture in picture goes on without one
//
import AVKit
import Combine
import SwiftUI

final class Player: NSObject {

    static let shared = Player()

    private let player = AVPlayer()
    private let buttons = PlayerButtons.Model()
    /// nil while the player is closed
    private var sitting: Sitting?
    private var controller: AVPlayerViewController?
    private var isInPicture = false

    private var ticks: Any?
    private var observers: Set<AnyCancellable> = []

    // MARK: - Opening and closing

    func open(_ sitting: Sitting) {
        close()
        self.sitting = sitting
        AVAudioSession.startWatching()

        let controller = AVPlayerViewController()
        controller.player = player
        controller.delegate = self
        addButtons(to: controller)
        self.controller = controller
        observe()
        UIApplication.shared.topController?.present(controller, animated: true)
        play(sitting.episode, at: sitting.second)
    }

    /// Only if this title is on
    func close(_ release: ReleaseLink) {
        guard sitting?.release == release else { return }
        controller?.dismiss(animated: true)
        close()
    }

    func close() {
        guard let sitting else { return }
        sitting.pause()
        if let ticks { player.removeTimeObserver(ticks) }
        ticks = nil
        observers = []
        player.replaceCurrentItem(with: nil)
        controller?.player = nil
        controller = nil
        self.sitting = nil
        isInPicture = false
        AVAudioSession.stopWatching()
    }

    // MARK: - Playing

    private func play(_ episode: Episode, at second: Double = 0) {
        guard let sitting else { return }
        buttons.offer = nil
        buttons.failure = nil

        let file = WatchingStore.video(of: episode, of: sitting.release.id)
        let isSaved = FileManager.default.fileExists(atPath: file.path)
        guard let url = isSaved ? file : episode.stream(for: .current) else {
            player.replaceCurrentItem(with: nil)
            buttons.failure = WatchingError.noVideo.localizedDescription
            return
        }
        let video = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: AniLibriaClient.userAgent]))
        video.externalMetadata = [
            Self.metadata(.commonIdentifierTitle, [episode.title, episode.name].compactMap(\.self).joined(separator: " · ")),
            Self.metadata(.iTunesMetadataTrackSubTitle, sitting.item.name),
        ]
        player.replaceCurrentItem(with: video)
        if second > 0 { player.seek(to: CMTime(seconds: second, preferredTimescale: 600)) }
        player.play()
    }

    private static func metadata(_ identifier: AVMetadataIdentifier, _ text: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = text as NSString
        item.extendedLanguageTag = "und"
        return item
    }

    private func observe() {
        // the time in the call itself can still be the one of the previous episode
        ticks = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        player.publisher(for: \.timeControlStatus)
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                if status == .paused { self?.sitting?.pause() }
            }
            .store(in: &observers)
        player.publisher(for: \.currentItem?.status)
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard status == .failed else { return }
                self?.buttons.failure = self?.player.currentItem?.error?.localizedDescription ?? "The video doesn't open."
            }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self, note.object as? AVPlayerItem === player.currentItem,
                      let next = sitting?.startNext() else { return }
                play(next)
            }
            .store(in: &observers)
    }

    private func tick() {
        guard let sitting else { return }
        sitting.tick(at: player.currentTime().seconds, of: player.currentItem?.duration.seconds,
                     isPlaying: player.timeControlStatus == .playing)
        updateButtons()
    }

    // MARK: - Buttons over the picture

    private func updateButtons() {
        guard let sitting else { return }
        let offer: PlayerButtons.Offer? = if let opening = sitting.episode.opening,
                                             sitting.second >= opening.start, sitting.second < opening.end - 3 {
            .skipOpening
        } else if sitting.isAtEnd, sitting.next != nil {
            .nextEpisode
        } else {
            nil
        }
        if buttons.offer != offer { buttons.offer = offer }
    }

    private func accept(_ offer: PlayerButtons.Offer) {
        guard let sitting else { return }
        switch offer {
        case .skipOpening:
            guard let end = sitting.episode.opening?.end else { return }
            player.seek(to: CMTime(seconds: end, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
            buttons.offer = nil
        case .nextEpisode:
            guard let next = sitting.next else { return }
            sitting.start(next)
            play(next)
        }
    }

    private func addButtons(to controller: AVPlayerViewController) {
        buttons.action = { [weak self] in self?.accept($0) }
        let host = UIHostingController(rootView: PlayerButtons(model: buttons))
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        host.view.translatesAutoresizingMaskIntoConstraints = false
        controller.addChild(host)
        controller.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.trailingAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.trailingAnchor, constant: -Waywatch.Space.x4),
            // above the timeline of the system controls
            host.view.bottomAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.bottomAnchor, constant: -112),
        ])
        host.didMove(toParent: controller)
    }
}

// MARK: - Full screen and picture in picture

extension Player: AVPlayerViewControllerDelegate {

    func playerViewController(_ controller: AVPlayerViewController,
                              willEndFullScreenPresentationWithAnimationCoordinator coordinator: any UIViewControllerTransitionCoordinator) {
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            // a swipe down can be taken back
            guard let self, !context.isCancelled, !isInPicture, controller === self.controller else { return }
            close()
        }
    }

    func playerViewControllerWillStartPictureInPicture(_ controller: AVPlayerViewController) { isInPicture = true }

    func playerViewController(_ controller: AVPlayerViewController, failedToStartPictureInPictureWithError error: any Error) {
        isInPicture = false
    }

    func playerViewController(_ controller: AVPlayerViewController,
                              restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        // closed because something else is being opened: the small window only has to go away
        guard controller === self.controller, controller.presentingViewController == nil,
              let top = UIApplication.shared.topController else { return completionHandler(true) }
        top.present(controller, animated: true) { completionHandler(true) }
    }

    func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) {
        isInPicture = false
        // closed right in the small window
        if controller.presentingViewController == nil, controller === self.controller { close() }
    }
}

// MARK: - Shared with the embedded player

extension AVAudioSession {

    /// Without this, the silent switch would mute the video
    static func startWatching() {
        try? sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? sharedInstance().setActive(true)
    }

    /// Music that was playing before may go on
    static func stopWatching() { try? sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
}

extension UIApplication {
    /// The screen above all the others, the next one is presented from it
    var topController: UIViewController? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

// MARK: - View

struct PlayerButtons: View {

    enum Offer { case skipOpening, nextEpisode }

    @Observable
    final class Model {
        var offer: Offer?
        var failure: String?
        @ObservationIgnored var action: (Offer) -> Void = { _ in }
    }

    let model: Model

    var body: some View {
        VStack(alignment: .trailing) {
            if let failure = model.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .padding(Waywatch.Space.x3)
                    .glassEffect()
            }
            switch model.offer {
            case .skipOpening:
                Button("Skip Opening", systemImage: "forward.fill") { model.action(.skipOpening) }
            case .nextEpisode:
                Button("Next Episode", systemImage: "forward.end.fill") { model.action(.nextEpisode) }
            case nil:
                EmptyView()
            }
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .animation(.snappy, value: model.offer)
        // the video is dark whatever the theme is
        .environment(\.colorScheme, .dark)
    }
}
