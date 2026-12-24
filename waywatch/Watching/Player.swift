//
//  Player.swift
//  waywatch
//
//  The system video player, which also keeps the place, the progress and the time.
//  It outlives the screen it was opened from: a picture in picture goes on without one
//
import AVKit
import Combine
import SwiftData
import SwiftUI

final class Player: NSObject {

    static let shared = Player()

    /// What is on now
    private struct Show {
        let item: LibraryItem
        let release: Int
        let episodes: [Episode]
        let context: ModelContext
        var episode: Episode
        /// the line where the ending starts is behind
        var isFinished = false

        var next: Episode? { episodes.firstIndex(of: episode).flatMap { episodes.dropFirst($0 + 1).first } }
    }

    private let player = AVPlayer()
    private let buttons = PlayerButtons.Model()
    private var show: Show?
    private var controller: AVPlayerViewController?
    private var isInPicture = false

    /// Ticks come every second, so a longer silence is not watching
    private var clock = ReadingClock(patience: 5)
    /// One for as long as the player is open, however many episodes are watched
    private var session: Session?
    private var finishedCount = 0
    private var savedSeconds = 0.0
    private var savedPlace = 0.0

    /// Episodes started one after another without anybody touching the player
    private var untouched = 0
    private static let untouchedLimit = 3

    private var ticks: Any?
    private var observers: Set<AnyCancellable> = []

    // MARK: - Opening and closing

    func open(_ episode: Episode, at second: Double = 0, in episodes: [Episode], of item: LibraryItem, context: ModelContext) {
        close()
        guard let release = item.releaseId else { return }
        show = Show(item: item, release: release, episodes: episodes, context: context, episode: episode)

        // without this, the silent switch would mute the video
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        let controller = AVPlayerViewController()
        controller.player = player
        controller.delegate = self
        addButtons(to: controller)
        self.controller = controller
        observe()
        Self.topController?.present(controller, animated: true)
        play(episode, at: second)
    }

    /// Only if this title is on
    func close(_ release: Int) {
        guard show?.release == release else { return }
        controller?.dismiss(animated: true)
        close()
    }

    private func close() {
        guard show != nil else { return }
        clock.pause()
        save()
        if let ticks { player.removeTimeObserver(ticks) }
        ticks = nil
        observers = []
        player.replaceCurrentItem(with: nil)
        controller?.player = nil
        controller = nil
        show = nil
        session = nil
        clock = ReadingClock(patience: clock.patience)
        finishedCount = 0
        savedSeconds = 0
        untouched = 0
        isInPicture = false
        // music that was playing before may go on
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static var topController: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    // MARK: - Playing

    private func play(_ episode: Episode, at second: Double = 0) {
        guard let show else { return }
        self.show?.episode = episode
        self.show?.isFinished = false
        savedPlace = second
        buttons.offer = nil
        buttons.failure = nil

        let file = WatchingStore.video(of: episode, of: show.release)
        let isSaved = FileManager.default.fileExists(atPath: file.path)
        guard let url = isSaved ? file : episode.stream(for: .current) else {
            player.replaceCurrentItem(with: nil)
            buttons.failure = WatchingError.noVideo.localizedDescription
            return
        }
        let video = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: AniLibriaClient.userAgent]))
        video.externalMetadata = [
            Self.metadata(.commonIdentifierTitle, [episode.title, episode.name].compactMap(\.self).joined(separator: " · ")),
            Self.metadata(.iTunesMetadataTrackSubTitle, show.item.name),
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
        ticks = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(at: time.seconds) }
        }
        player.publisher(for: \.timeControlStatus)
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard status == .paused else { return }
                self?.clock.pause()
                self?.save()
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
                guard let self, note.object as? AVPlayerItem === player.currentItem else { return }
                playNextByItself()
            }
            .store(in: &observers)
    }

    private func tick(at second: Double) {
        guard let show, second.isFinite else { return }
        // while the video is loading nobody watches it
        let isPlaying = player.timeControlStatus == .playing
        if isPlaying { clock.touch() } else { clock.pause() }

        // moving the slider there and back doesn't finish an episode
        if !show.isFinished, isPlaying, second >= finishLine(of: show.episode) {
            self.show?.isFinished = true
            if show.context.finish(show.episode, in: show.episodes, of: show.item) { finishedCount += 1 }
            save()
        } else if abs(second - savedPlace) >= 10 || clock.seconds - savedSeconds >= 60 {
            // the app can be stopped at any moment
            save()
        }
        updateButtons(at: second)
    }

    /// The ending is not worth staying for, and neither are the last minutes where nobody has marked it
    private func finishLine(of episode: Episode) -> Double {
        let measured = player.currentItem?.duration.seconds ?? 0
        let length = measured.isFinite && measured > 0 ? measured : episode.seconds ?? .infinity
        if let ending = episode.ending, ending.start > length / 2, ending.start < length { return ending.start }
        return length * 0.9
    }

    private func save() {
        guard let show else { return }
        let second = player.currentTime().seconds
        if !show.isFinished, second.isFinite, second >= 10 {
            show.context.savePlace(second, in: show.episode, of: show.item)
            savedPlace = second
        }
        session = show.context.saveSitting(session, seconds: Int(clock.seconds), units: finishedCount, of: show.item)
        savedSeconds = clock.seconds
    }

    // MARK: - Buttons over the picture

    private func updateButtons(at second: Double) {
        guard let show else { return }
        let offer: PlayerButtons.Offer? = if let opening = show.episode.opening, second >= opening.start, second < opening.end - 3 {
            .skipOpening
        } else if show.isFinished, second >= finishLine(of: show.episode), show.next != nil {
            .nextEpisode
        } else {
            nil
        }
        if buttons.offer != offer { buttons.offer = offer }
    }

    private func accept(_ offer: PlayerButtons.Offer) {
        guard let show else { return }
        untouched = 0
        switch offer {
        case .skipOpening:
            guard let end = show.episode.opening?.end else { return }
            player.seek(to: CMTime(seconds: end, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
            buttons.offer = nil
        case .nextEpisode:
            if let next = show.next { play(next) }
        }
    }

    /// Stops after a few: whoever fell asleep didn't watch the whole season
    private func playNextByItself() {
        guard let next = show?.next, untouched < Self.untouchedLimit else { return }
        untouched += 1
        play(next)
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
        guard controller.presentingViewController == nil, let top = Self.topController else { return completionHandler(true) }
        top.present(controller, animated: true) { completionHandler(true) }
    }

    func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) {
        isInPicture = false
        // closed right in the small window
        if controller.presentingViewController == nil, controller === self.controller { close() }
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
