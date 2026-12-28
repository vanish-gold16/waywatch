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
    private var choice: UIView?
    /// nil while the player is closed
    private var sitting: Sitting?
    private var controller: AVPlayerViewController?
    private var isInPicture = false

    private var ticks: Any?
    private var observers: Set<AnyCancellable> = []
    /// Several sound tracks in one file, nil until the usual one is picked
    private var sounds: AVMediaSelectionGroup?
    private var heard: AVMediaSelectionOption?
    /// From the file or added to it, nil when there are none
    private var subtitles: AVMediaSelectionGroup?
    /// Whether the system shows subtitles, nil until the added ones are on
    private var captions: MACaptionAppearanceDisplayType?
    private static let hidesSubtitlesKey = "hidesSubtitles"
    private static let subtitleLanguageKey = "subtitleLanguage"
    private var playsAfterSheet = false
    private var started = Date.distantPast
    /// The system is still choosing by itself then. It writes down what the user picks with a delay, and with
    /// a new video goes back to what is written: a choice made right before the next episode would be lost
    private var isStarting: Bool { started.timeIntervalSinceNow > -2 }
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
        buttons.sitting = nil
        buttons.noting = nil
        buttons.commenting = nil
        isInPicture = false
        AVAudioSession.stopWatching()
    }

    // MARK: - Playing

    /// The sitting knows what is on and where it begins
    private func play() {
        guard let sitting else { return }
        if captions != nil { keepSubtitles() }
        buttons.sitting = sitting
        buttons.episode = sitting.episode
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
        let video = AVPlayerItem(asset: AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: Guest.usualName]))
        describe(video)
        player.replaceCurrentItem(with: video)
        copy = isCopy ? url : nil
        started = .now
        if sitting.second > 0 { player.seek(to: CMTime(seconds: sitting.second, preferredTimescale: 600)) }
        player.play()
        sounds = nil
        heard = nil
        subtitles = nil
        captions = nil
        showTracks()
        Task { await findTracks(in: video) }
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
        NotificationCenter.default.publisher(for: AVPlayerItem.mediaSelectionDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.keepSubtitles()
                self?.keepLanguage()
                self?.showTracks()
            }
            .store(in: &observers)
        // the system controls don't say when they come and go, but the status bar does it with them
        Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
            .map { [weak self] _ in self?.controller?.prefersStatusBarHidden == false }
            .removeDuplicates()
            .sink { [weak self] in
                self?.buttons.areControlsShown = $0
                // without them the touches are for the video
                self?.choice?.isUserInteractionEnabled = $0
            }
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

    // MARK: - What the system says about the video

    /// On the screen, where the episode has its own place, and with the phone locked
    private func describe(_ video: AVPlayerItem) {
        guard let sitting else { return }
        let item = sitting.item, episode = sitting.episode
        var facts = [Self.metadata(.commonIdentifierTitle, item.name as NSString)]
        if item.type != .movie {
            let name = [episode.title, sitting.name(of: episode)].compactMap(\.self).joined(separator: " · ")
            facts.append(Self.metadata(.commonIdentifierArtist, name as NSString))
        }
        video.externalMetadata = facts
        guard let poster = item.media.poster else { return }
        Task {
            // without it the system takes the picture that is inside the file
            guard let (data, _) = try? await URLSession.shared.data(from: poster),
                  let picture = UIImage(data: data)?.jpegData(compressionQuality: 0.9) else { return }
            video.externalMetadata = facts + [Self.metadata(.commonIdentifierArtwork, picture as NSData)]
        }
    }

    private static func metadata(_ identifier: AVMetadataIdentifier, _ value: NSCopying & NSObjectProtocol) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value
        if value is NSData { item.dataType = kCMMetadataBaseDataType_JPEG as String }
        item.extendedLanguageTag = "und"
        return item
    }

    // MARK: - Sound and subtitles

    /// The system begins every video with the language of the phone, and forgets what was picked instead
    private func findTracks(in video: AVPlayerItem) async {
        let sounds = try? await video.asset.loadMediaSelectionGroup(for: .audible)
        let subtitles = try? await video.asset.loadMediaSelectionGroup(for: .legible)
        guard let sitting, video === player.currentItem else { return }
        if let sounds, sounds.choices.count > 1 {
            let names = sounds.names
            if let index = sitting.sounds.lazy.compactMap(names.firstIndex).first { video.select(sounds.choices[index], in: sounds) }
            self.sounds = sounds
        }
        if let subtitles, !subtitles.choices.isEmpty {
            self.subtitles = subtitles
            keepLanguage()
        }
        showTracks()
    }

    /// What there is to choose from, and what is on, whoever has picked it: the system controls have the same lists
    private func showTracks() {
        let picked = player.currentItem?.currentMediaSelection
        let place = { (group: AVMediaSelectionGroup?) in
            group.flatMap { group in picked?.selectedMediaOption(in: group).flatMap(group.choices.firstIndex) }
        }
        buttons.sounds = sounds?.names ?? []
        buttons.sound = place(sounds)
        buttons.subtitles = subtitles?.names ?? []
        buttons.subtitle = place(subtitles)
    }

    private func choose(sound index: Int) {
        guard let sounds else { return }
        // otherwise it would look like the choice of the system
        heard = heard ?? player.currentItem?.currentMediaSelection.selectedMediaOption(in: sounds)
        player.currentItem?.select(sounds.choices[index], in: sounds)
        rememberSound()
    }

    /// The same that the system controls do, so the next episode begins with it too. nil switches them off
    private func choose(subtitle index: Int?) {
        guard let subtitles else { return }
        let option = index.map { subtitles.choices[$0] }
        player.currentItem?.select(option, in: subtitles)
        if let language = option?.extendedLanguageTag { MACaptionAppearanceAddSelectedLanguage(.user, language as CFString) }
        MACaptionAppearanceSetDisplayType(.user, option == nil ? .forcedOnly : .alwaysOn)
        if copy != nil {
            captions = option == nil ? .forcedOnly : .alwaysOn
            UserDefaults.standard.set(option == nil, forKey: Self.hidesSubtitlesKey)
            if let language = option?.extendedLanguageTag { UserDefaults.standard.set(language, forKey: Self.subtitleLanguageKey) }
        }
    }

    /// The system picks by itself while the video is loading, so only what changes later was picked by the user
    private func rememberSound() {
        guard let sounds, let option = player.currentItem?.currentMediaSelection.selectedMediaOption(in: sounds) else { return }
        if let heard, heard != option, let index = sounds.choices.firstIndex(of: option) {
            sitting?.choose(sound: sounds.names[index], language: option.englishName)
        }
        heard = option
    }

    /// Whoever has added subtitles wants to see them, until Off is picked in the menu. The system remembers
    /// only the language: with every player it goes back to showing them when the sound is a foreign one
    private func keepSubtitles() {
        guard copy != nil else { return }
        let type = MACaptionAppearanceGetDisplayType(.user), defaults = UserDefaults.standard
        let usual: MACaptionAppearanceDisplayType = defaults.bool(forKey: Self.hidesSubtitlesKey) ? .forcedOnly : .alwaysOn
        if type == .automatic || isStarting && type != usual {
            MACaptionAppearanceSetDisplayType(.user, usual)
            captions = usual
        } else {
            if let captions, captions != type { defaults.set(type == .forcedOnly, forKey: Self.hidesSubtitlesKey) }
            captions = type
        }
    }

    /// The same for the language, whichever menu it was picked in
    private func keepLanguage() {
        guard copy != nil, let subtitles, let video = player.currentItem,
              let option = video.currentMediaSelection.selectedMediaOption(in: subtitles) else { return }
        let defaults = UserDefaults.standard
        if !isStarting {
            defaults.set(option.extendedLanguageTag, forKey: Self.subtitleLanguageKey)
        } else if let usual = defaults.string(forKey: Self.subtitleLanguageKey),
                  let best = AVMediaSelectionGroup.mediaSelectionOptions(
                      from: subtitles.choices, filteredAndSortedAccordingToPreferredLanguages: [usual]).first, best != option {
            video.select(best, in: subtitles)
            MACaptionAppearanceAddSelectedLanguage(.user, usual as CFString)
        }
    }

    // MARK: - Buttons over the picture

    private func updateOffer() {
        guard let sitting else { return }
        let offer: PlayerButtons.Offer? = if let opening = sitting.episode.opening,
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
        case .take(.skipOpening):
            guard let end = sitting.episode.opening?.end else { return }
            player.seek(to: CMTime(seconds: end, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
            buttons.offer = nil
        case .take(.nextEpisode):
            if let next = sitting.next { perform(.start(next)) }
        case .start(let episode):
            sitting.start(episode)
            play()
        case .hear(let index):
            choose(sound: index)
        case .read(let index):
            choose(subtitle: index)
        case .note:
            // nobody can write and watch at the same time
            wait()
            buttons.noting = sitting.notePlace
        case .comments:
            wait()
            buttons.commenting = sitting.commentPlace
        case .open(let note):
            guard let second = note.second else { return }
            sitting.visitNote()
            player.seek(to: CMTime(seconds: second, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            playsAfterSheet = true
        case .goOn:
            if playsAfterSheet { player.play() }
        }
    }

    /// Until the sheet is closed
    private func wait() {
        playsAfterSheet = player.timeControlStatus != .paused
        player.pause()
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
            // above the title and the timeline
            line.bottomAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.bottomAnchor, constant: -112),
        ])
        // two views, because one would catch the touches between them
        let choice = host(PlayerChoice(model: buttons), in: controller)
        let offer = host(PlayerOffer(model: buttons), in: controller)
        self.choice = choice
        NSLayoutConstraint.activate([
            choice.leadingAnchor.constraint(equalTo: line.leadingAnchor),
            offer.trailingAnchor.constraint(equalTo: line.trailingAnchor),
        ])
        // upright they are one above the other, and the offer stays where it is when the rest goes away
        let upright = [choice.trailingAnchor.constraint(equalTo: line.trailingAnchor),
                       choice.bottomAnchor.constraint(equalTo: line.bottomAnchor),
                       offer.bottomAnchor.constraint(equalTo: line.bottomAnchor, constant: -112)]
        // on its side there is room for both, but the big buttons are in the middle, and on a small phone right above
        let wide = [choice.trailingAnchor.constraint(equalTo: controller.view.centerXAnchor, constant: -52),
                    choice.bottomAnchor.constraint(equalTo: line.bottomAnchor, constant: 14),
                    offer.bottomAnchor.constraint(equalTo: line.bottomAnchor)]
        let arrange = { (controller: AVPlayerViewController) in
            let isWide = controller.traitCollection.verticalSizeClass == .compact
            NSLayoutConstraint.deactivate(isWide ? upright : wide)
            NSLayoutConstraint.activate(isWide ? wide : upright)
        }
        arrange(controller)
        controller.registerForTraitChanges([UITraitVerticalSizeClass.self]) { (controller: AVPlayerViewController, _) in arrange(controller) }
    }

    private func host(_ buttons: some View, in controller: AVPlayerViewController) -> UIView {
        let host = UIHostingController(rootView: buttons)
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        host.view.translatesAutoresizingMaskIntoConstraints = false
        controller.addChild(host)
        controller.view.addSubview(host.view)
        host.didMove(toParent: controller)
        return host.view
    }
}

// MARK: - Tracks

private extension AVMediaSelectionGroup {
    /// Signs and foreign words are not for choosing: the system shows them when the rest of the subtitles is off
    var choices: [AVMediaSelectionOption] {
        Self.mediaSelectionOptions(from: options, withoutMediaCharacteristics: [.containsOnlyForcedSubtitles])
    }

    /// "Russian", "Russian 2", "English": two translations into one language are often called the same
    var names: [String] {
        var counts: [String: Int] = [:]
        return choices.map { option in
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

enum PlayerButtons {

    enum Action {
        case take(Offer)
        case start(Episode)
        /// Places in the lists of the model
        case hear(Int)
        case read(Int?)
        case note
        case open(Note)
        case comments
        /// The note is written, or the comments are read
        case goOn
    }

    /// What makes sense only for a while
    enum Offer {
        case skipOpening, nextEpisode

        var title: String {
            switch self {
            case .skipOpening: "Skip Opening"
            case .nextEpisode: "Next Episode"
            }
        }

        var icon: String {
            switch self {
            case .skipOpening: "forward.fill"
            case .nextEpisode: "forward.end.fill"
            }
        }
    }

    @Observable
    final class Model {
        var sitting: Sitting?
        /// The sitting doesn't tell when it changes
        var episode: Episode?
        /// Names, and the place of the one that is on
        var sounds: [String] = []
        var sound: Int?
        var subtitles: [String] = []
        var subtitle: Int?
        /// The ones of the system. The buttons that choose come and go with them
        var areControlsShown = false
        /// Stays without them too, for as long as it makes sense
        var offer: Offer?
        var failure: String?
        /// The moment that something is being written about
        var noting: NotePlace?
        var commenting: CommentPlace?
        @ObservationIgnored var perform: (Action) -> Void = { _ in }
    }
}

/// Which episode, with what sound and subtitles, and what is written about it
private struct PlayerChoice: View {

    @Bindable var model: PlayerButtons.Model

    @Environment(\.verticalSizeClass) private var height
    @State private var isChoosing = false

    var body: some View {
        VStack(alignment: .leading) {
            if let failure = model.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    // the view is as wide as it wants to be, and a long text would want more than the screen
                    .frame(idealWidth: 300)
                    .padding(Waywatch.Space.x3)
                    .glassEffect(in: .rect(cornerRadius: Waywatch.Space.x6))
            }
            Group {
                HStack(spacing: Waywatch.Space.x2) {
                    if let sitting = model.sitting, let episode = model.episode, sitting.item.type != .movie {
                        EpisodeBar(sitting: sitting, episode: episode, isChoosing: $isChoosing) { model.perform(.start($0)) }
                    }
                    if height == .compact { talkMenu }
                }
                // on its side the phone has room for the tracks among the system controls, upright they are hidden in a menu there
                if height != .compact {
                    HStack {
                        tracks
                        talkButtons
                            .labelStyle(.iconOnly)
                            .buttonBorderShape(.circle)
                    }
                }
            }
            // not taken away: an open list would go with them
            .opacity(model.areControlsShown ? 1 : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: model.areControlsShown)
        .onThePicture()
        .sheet(item: $model.noting) { model.perform(.goOn) } content: { place in
            if let item = model.sitting?.item {
                NoteSheet(item: item, place: place, notes: notes) { model.perform(.open($0)) }
                    .preferredColorScheme(.dark)
            }
        }
        .sheet(item: $model.commenting) { model.perform(.goOn) } content: { place in
            if let item = model.sitting?.item {
                CommentsSheet(item: item, place: place)
                    .preferredColorScheme(.dark)
            }
        }
    }

    /// The sitting doesn't tell when the episode changes, but this view is drawn again with it
    private var notes: [Note] { model.episode == nil ? [] : model.sitting?.notes ?? [] }

    @ViewBuilder
    private var talkButtons: some View {
        Button(notes.buttonTitle, systemImage: notes.buttonIcon) { model.perform(.note) }
        if let type = model.sitting?.item.type { CommentsButton(type: type) { model.perform(.comments) } }
    }

    /// Next to two buttons the name of the episode wouldn't fit
    @ViewBuilder
    private var talkMenu: some View {
        if let type = model.sitting?.item.type {
            TalkMenu(type: type, notes: notes) { model.perform(.note) } onComments: { model.perform(.comments) }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
        }
    }

    @ViewBuilder
    private var tracks: some View {
        Group {
            if model.sounds.count > 1 {
                Menu {
                    Picker("Sound", selection: Binding { model.sound } set: { if let index = $0 { model.perform(.hear(index)) } }) {
                        ForEach(Array(model.sounds.enumerated()), id: \.offset) { Text($1).tag(Int?($0)) }
                    }
                } label: {
                    Label(model.sound.map { model.sounds[$0] } ?? "Sound", systemImage: "waveform")
                }
                .accessibilityLabel("Sound")
            }
            if !model.subtitles.isEmpty {
                Menu {
                    Picker("Subtitles", selection: Binding { model.subtitle } set: { model.perform(.read($0)) }) {
                        Text("Off").tag(Int?.none)
                        ForEach(Array(model.subtitles.enumerated()), id: \.offset) { Text($1).tag(Int?($0)) }
                    }
                } label: {
                    Label(model.subtitle.map { model.subtitles[$0] } ?? "Off", systemImage: "captions.bubble")
                }
                .accessibilityLabel("Subtitles")
            }
        }
        .menuOrder(.fixed)
        .lineLimit(1)
    }
}

private struct PlayerOffer: View {

    let model: PlayerButtons.Model

    var body: some View {
        ZStack {
            if let offer = model.offer {
                Button(offer.title, systemImage: offer.icon) { model.perform(.take(offer)) }
            }
        }
        .animation(.snappy, value: model.offer)
        .onThePicture()
    }
}

private extension View {
    func onThePicture() -> some View {
        buttonStyle(.glass)
            .controlSize(.large)
            // the video is dark whatever the theme is
            .environment(\.colorScheme, .dark)
    }
}
