//
//  Player.swift
//  waywatch
//
//  The system video player, for the sites that give the videos themselves and for the user's own files.
//  It outlives the screen it was opened from: a picture in picture goes on without one
//
import AVKit
import Combine
import MediaAccessibility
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
    /// Several sound tracks in one file, nil until the usual one is picked
    private var sounds: AVMediaSelectionGroup?
    private var heard: AVMediaSelectionOption?
    /// Whether the system shows subtitles, nil until the added ones are on
    private var captions: MACaptionAppearanceDisplayType?
    private static let hidesSubtitlesKey = "hidesSubtitles"
    /// The video with the added subtitles in it, for as long as it is on
    private var copy: URL? {
        didSet { if let oldValue { try? FileManager.default.removeItem(at: oldValue) } }
    }
    private var copying: Task<Void, Never>?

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
        play()
    }

    /// Only if this title is on
    func close(_ release: ReleaseLink) {
        guard sitting?.release == release else { return }
        controller?.dismiss(animated: true)
        close()
    }

    /// Only if it is the user's own file that is on
    func closeFile(of place: VideoPlace) {
        guard let sitting, sitting.release == nil, sitting.item.media.id == place.work,
              place.episode == nil || place.episode == sitting.episode.id else { return }
        controller?.dismiss(animated: true)
        close()
    }

    func close() {
        guard let sitting else { return }
        sitting.pause()
        if captions != nil { keepSubtitles() }
        if let ticks { player.removeTimeObserver(ticks) }
        ticks = nil
        observers = []
        stopCopying()
        player.replaceCurrentItem(with: nil)
        copy = nil
        captions = nil
        controller?.player = nil
        controller = nil
        self.sitting = nil
        isInPicture = false
        AVAudioSession.stopWatching()
    }

    // MARK: - Playing

    /// The sitting knows what is on and where it begins
    private func play() {
        guard let sitting else { return }
        if captions != nil { keepSubtitles() }
        buttons.hasPrevious = sitting.previous != nil
        buttons.hasNext = sitting.next != nil
        buttons.offer = nil
        buttons.failure = nil
        stopCopying()

        guard let url = sitting.video else {
            player.replaceCurrentItem(with: nil)
            buttons.failure = WatchingError.noVideo.localizedDescription
            return
        }
        let files = sitting.subtitles
        guard !files.isEmpty else { return start(url) }
        // the previous episode stays on the screen, without it a picture in picture would close
        player.pause()
        copying = Task {
            let joined = await Result { try await Subtitles.join(files, to: url) }
            guard !Task.isCancelled else {
                if let copy = try? joined.get() { try? FileManager.default.removeItem(at: copy) }
                return
            }
            copying = nil
            switch joined {
            case .success(let video): start(video, isCopy: true)
            case .failure(let error):
                start(url)
                buttons.failure = error.localizedDescription
            }
        }
    }

    private func stopCopying() {
        copying?.cancel()
        copying = nil
    }

    private func start(_ url: URL, isCopy: Bool = false) {
        guard let sitting else { return }
        let episode = sitting.episode
        let video = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: Guest.usualName]))
        let name = sitting.item.name
        video.externalMetadata = sitting.item.type == .movie ? [Self.metadata(.commonIdentifierTitle, name)] : [
            Self.metadata(.commonIdentifierTitle, [episode.title, episode.name].compactMap(\.self).joined(separator: " · ")),
            Self.metadata(.iTunesMetadataTrackSubTitle, name),
        ]
        player.replaceCurrentItem(with: video)
        copy = isCopy ? url : nil
        if sitting.second > 0 { player.seek(to: CMTime(seconds: sitting.second, preferredTimescale: 600)) }
        player.play()
        sounds = nil
        heard = nil
        captions = nil
        Task { await pickSound(for: video) }
    }

    /// The system begins every video with the language of the phone, and forgets what was picked instead
    private func pickSound(for video: AVPlayerItem) async {
        guard let sounds = try? await video.asset.loadMediaSelectionGroup(for: .audible), sounds.options.count > 1,
              let sitting, video === player.currentItem else { return }
        let names = sounds.names
        if let index = sitting.sounds.lazy.compactMap(names.firstIndex).first { video.select(sounds.options[index], in: sounds) }
        self.sounds = sounds
    }

    /// The system picks by itself while the video is loading, so only what changes later was picked by the user
    private func rememberSound() {
        guard let sounds, let option = player.currentItem?.currentMediaSelection.selectedMediaOption(in: sounds) else { return }
        if let heard, heard != option, let index = sounds.options.firstIndex(of: option) {
            sitting?.choose(sound: sounds.names[index], language: option.englishName)
        }
        heard = option
    }

    /// Whoever has added subtitles wants to see them, until Off is picked in the menu. The system remembers
    /// only the language: with every player it goes back to showing them when the sound is a foreign one
    private func keepSubtitles() {
        guard copy != nil else { return }
        let type = MACaptionAppearanceGetDisplayType(.user), defaults = UserDefaults.standard
        if type == .automatic {
            MACaptionAppearanceSetDisplayType(.user, defaults.bool(forKey: Self.hidesSubtitlesKey) ? .forcedOnly : .alwaysOn)
        } else if let captions, captions != type {
            defaults.set(type == .forcedOnly, forKey: Self.hidesSubtitlesKey)
        }
        captions = type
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
                      sitting?.startNext() == true else { return }
                play()
            }
            .store(in: &observers)
        // the system controls don't say when they come and go, but the status bar does it with them
        Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
            .map { [weak self] _ in self?.controller?.prefersStatusBarHidden == false }
            .removeDuplicates()
            .sink { [weak self] in self?.buttons.areControlsShown = $0 }
            .store(in: &observers)
    }

    private func tick() {
        // meanwhile the time is still the one of the previous episode
        guard let sitting, copying == nil else { return }
        let isPlaying = player.timeControlStatus == .playing
        sitting.tick(at: player.currentTime().seconds, of: player.currentItem?.duration.seconds, isPlaying: isPlaying)
        if isPlaying {
            rememberSound()
            keepSubtitles()
        }
        updateOffer()
    }

    // MARK: - Buttons over the picture

    private func updateOffer() {
        guard let sitting else { return }
        let offer: PlayerButtons.Action? = if let opening = sitting.episode.opening,
                                              sitting.second >= opening.start, sitting.second < opening.end - 3 {
            .skipOpening
        } else if sitting.isAtEnd, sitting.following != nil {
            .nextEpisode
        } else {
            nil
        }
        if buttons.offer != offer { buttons.offer = offer }
    }

    private func perform(_ action: PlayerButtons.Action) {
        guard let sitting else { return }
        switch action {
        case .skipOpening:
            guard let end = sitting.episode.opening?.end else { return }
            player.seek(to: CMTime(seconds: end, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
            buttons.offer = nil
        case .previousEpisode, .nextEpisode:
            guard let episode = action == .nextEpisode ? sitting.next : sitting.previous else { return }
            sitting.start(episode)
            play()
        }
    }

    private func addButtons(to controller: AVPlayerViewController) {
        buttons.perform = { [weak self] in self?.perform($0) }
        // in line with the system controls: they keep to the safe area, and to a margin where there is none
        let line = UILayoutGuide()
        controller.view.addLayoutGuide(line)
        let width = line.widthAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.widthAnchor)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            width,
            line.widthAnchor.constraint(lessThanOrEqualTo: controller.view.widthAnchor, constant: -40),
            line.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            // above the timeline
            line.bottomAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.bottomAnchor, constant: -112),
        ])
        // two views, because one would catch the touches between them
        for side in HorizontalEdge.allCases {
            let host = UIHostingController(rootView: PlayerButtons(side: side, model: buttons))
            host.view.backgroundColor = .clear
            host.sizingOptions = .intrinsicContentSize
            host.view.translatesAutoresizingMaskIntoConstraints = false
            controller.addChild(host)
            controller.view.addSubview(host.view)
            NSLayoutConstraint.activate([
                side == .leading
                    ? host.view.leadingAnchor.constraint(equalTo: line.leadingAnchor)
                    : host.view.trailingAnchor.constraint(equalTo: line.trailingAnchor),
                host.view.bottomAnchor.constraint(equalTo: line.bottomAnchor),
            ])
            host.didMove(toParent: controller)
        }
    }
}

// MARK: - Sound tracks

private extension AVMediaSelectionGroup {
    /// "Russian", "Russian 2", "English": two translations into one language are often called the same
    var names: [String] {
        var counts: [String: Int] = [:]
        return options.map { option in
            let name = option.englishName, count = counts[name, default: 0] + 1
            counts[name] = count
            return count == 1 ? name : "\(name) \(count)"
        }
    }
}

private extension AVMediaSelectionOption {
    /// The same after the language of the phone changes
    var englishName: String { displayName(with: Locale(identifier: "en")) }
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

    enum Action {
        case skipOpening, previousEpisode, nextEpisode

        var title: String {
            switch self {
            case .skipOpening: "Skip Opening"
            case .previousEpisode: "Previous Episode"
            case .nextEpisode: "Next Episode"
            }
        }

        var icon: String {
            switch self {
            case .skipOpening: "forward.fill"
            case .previousEpisode: "backward.end.fill"
            case .nextEpisode: "forward.end.fill"
            }
        }
    }

    @Observable
    final class Model {
        var hasPrevious = false
        var hasNext = false
        /// The ones of the system. The buttons for other episodes come and go with them
        var areControlsShown = false
        /// Stays without them too, for as long as it makes sense
        var offer: Action?
        var failure: String?
        @ObservationIgnored var perform: (Action) -> Void = { _ in }
    }

    /// The other episodes are on one side, what is offered on the other, so nothing moves under the finger
    let side: HorizontalEdge
    let model: Model

    var body: some View {
        Group {
            switch side {
            case .leading: episodes
            case .trailing: offer
            }
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        // the video is dark whatever the theme is
        .environment(\.colorScheme, .dark)
    }

    private var episodes: some View {
        VStack(alignment: .leading) {
            if let failure = model.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    // the view is as wide as it wants to be, and a long text would want more than the screen
                    .frame(idealWidth: 300)
                    .padding(Waywatch.Space.x3)
                    .glassEffect(in: .rect(cornerRadius: Waywatch.Space.x6))
            }
            if model.areControlsShown {
                HStack {
                    if model.hasPrevious { button(for: .previousEpisode) }
                    if model.hasNext { button(for: .nextEpisode) }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
            }
        }
        .animation(.snappy, value: model.areControlsShown)
    }

    private var offer: some View {
        ZStack {
            if let offer = model.offer { button(for: offer) }
        }
        .animation(.snappy, value: model.offer)
    }

    private func button(for action: Action) -> some View {
        Button(action.title, systemImage: action.icon) { model.perform(action) }
    }
}
