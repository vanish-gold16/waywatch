//
//  EmbeddedPlayer.swift
//  waywatch
//
//  The player of Kodik, shown whole like on every site that embeds it: with its own buttons and
//  its own adverts. It tells the page around it what it is doing, which is enough for the journal
//
import AVFoundation
import SwiftUI
import WebKit

@Observable
final class EmbeddedPlayer: NSObject {

    private(set) var episode: Episode
    /// nil while they are being loaded
    private(set) var translations: [Translation]?
    private(set) var translation: Translation?
    private(set) var failure: String?
    /// The moment that something is being written about
    var noting: NotePlace?
    var commenting: CommentPlace?

    @ObservationIgnored let sitting: Sitting
    @ObservationIgnored let page: WKWebView
    /// Every page has its own number: the last words of the old one can come after the new one
    @ObservationIgnored private var pageNumber = 0
    @ObservationIgnored private var length: Double?
    @ObservationIgnored private var isPlaying = false
    @ObservationIgnored private var playsAfterSheet = false
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// The name the page sends its messages under
    private static let channel = "player"
    /// The player starts with 360p and keeps another choice only until the app is closed: WebKit lets
    /// an embedded site remember no longer. And it loads nothing until its button is touched, but the user
    /// has already touched "Watch" in the app. The player is right inside our page, the adverts are deeper
    private static let start = """
        if (self !== top && parent === top) {
            localStorage.quality ??= 720
            // the page may be ready before this runs, so there is no event to wait for
            const touching = setInterval(() => {
                const button = document.querySelector(".play_button")
                // the question about the age is for the user
                if (button && !document.querySelector(".preview-confirmation")) button.click()
                else clearInterval(touching)
            }, 300)
        }
        """
    /// Without an address of its own, every page would make the player forget the chosen quality
    private static let address = URL(string: "https://localhost")

    static func open(_ sitting: Sitting) {
        AVAudioSession.startWatching()
        let player = EmbeddedPlayer(sitting)
        let screen = UIHostingController(rootView: EmbeddedPlayerView(player: player))
        screen.modalPresentationStyle = .fullScreen
        UIApplication.shared.topController?.present(screen, animated: true)
        player.load()
    }

    private init(_ sitting: Sitting) {
        self.sitting = sitting
        episode = sitting.episode
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.start, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient))
        page = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        page.isOpaque = false
        page.backgroundColor = .black
        page.scrollView.isScrollEnabled = false
        page.navigationDelegate = self
        // the page keeps its listener, so `close` has to take it away
        page.configuration.userContentController.add(self, name: Self.channel)
    }

    func close() {
        loading?.cancel()
        sitting.pause()
        page.configuration.userContentController.removeAllScriptMessageHandlers()
        page.loadHTMLString("", baseURL: nil)
        AVAudioSession.stopWatching()
    }

    // MARK: - Episodes and translations

    func play(_ episode: Episode) {
        sitting.start(episode)
        load()
    }

    func choose(_ translation: Translation) {
        sitting.choose(translation)
        self.translation = translation
        show(translation)
    }

    func load() {
        episode = sitting.episode
        translations = nil
        translation = nil
        failure = nil
        length = nil
        isPlaying = false
        clear()
        loading?.cancel()
        loading = Task {
            do {
                let translations = try await AnimeLibClient().translations(of: episode)
                guard !Task.isCancelled else { return }
                self.translations = translations
                translation = usual(among: translations)
                if let translation { show(translation) }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    /// What the user has picked before, otherwise the dub that most people watch
    private func usual(among translations: [Translation]) -> Translation? {
        sitting.translations.lazy.compactMap { team in translations.first { $0.team == team } }.first
            ?? translations.first { !$0.isSubtitles } ?? translations.first
    }

    // MARK: - Notes and comments

    /// Nobody can write and watch at the same time
    func writeNote() {
        wait()
        noting = sitting.notePlace
    }

    func readComments() {
        wait()
        commenting = sitting.commentPlace
    }

    /// Until the sheet is closed
    private func wait() {
        playsAfterSheet = isPlaying
        order("pause")
    }

    func open(_ note: Note) {
        guard let second = note.second else { return }
        sitting.visitNote()
        order("seek", details: "seconds: \(second)")
        playsAfterSheet = true
    }

    /// The note is written, or the comments are read
    func goOn() { if playsAfterSheet { order("play") } }

    // MARK: - Page

    /// The player listens to the page around it as well
    private func order(_ method: String, details: String? = nil) {
        let value = ["method: \"\(method)\"", details].compactMap(\.self).joined(separator: ", ")
        page.evaluateJavaScript("""
            document.querySelector("iframe")?.contentWindow.postMessage({ key: "kodik_player_api", value: { \(value) } }, "*")
            """)
    }

    private func clear() {
        pageNumber += 1
        page.loadHTMLString("<body style=\"background: black\">", baseURL: nil)
    }

    private func show(_ translation: Translation) {
        pageNumber += 1
        let address = translation.player.appending(queryItems: [
            // the same list is on the screen below
            URLQueryItem(name: "translations", value: "false"),
            URLQueryItem(name: "start_from", value: String(Int(sitting.second))),
        ])
        guard let host = address.host() else { return }
        page.loadHTMLString("""
            <!DOCTYPE html>
            <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
            <meta name="referrer" content="no-referrer">
            <style>
            body { margin: 0; background: black; overflow: hidden }
            iframe { position: fixed; width: 100%; height: 100%; border: 0 }
            </style>
            <script>
            addEventListener("message", ({ origin, data }) => {
                if (origin !== "https://\(host)" || !data.key) return
                webkit.messageHandlers.\(Self.channel).postMessage({ page: \(pageNumber), key: data.key, value: data.value })
            })
            </script>
            <iframe src="\(address.absoluteString.replacing("&", with: "&amp;"))"
                allow="autoplay *; fullscreen *" allowfullscreen></iframe>
            """, baseURL: Self.address)
    }
}

// MARK: - What the page tells

extension EmbeddedPlayer: WKScriptMessageHandler {

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["page"] as? Int == pageNumber else { return }
        let value = body["value"]
        switch body["key"] as? String {
        case "kodik_player_duration_update":
            length = value as? Double
        // every second of the video; an advert doesn't send them
        case "kodik_player_time_update":
            isPlaying = true
            if let second = value as? Double { sitting.tick(at: second, of: length, isPlaying: true) }
        case "kodik_player_seek":
            if let second = (value as? [String: Any])?["time"] as? Double { sitting.tick(at: second, of: length, isPlaying: false) }
        case "kodik_player_pause":
            isPlaying = false
            sitting.pause()
        case "kodik_player_video_ended":
            if sitting.startNext() { load() }
        default:
            break
        }
    }
}

extension EmbeddedPlayer: WKNavigationDelegate {

    /// An advert must not take the place of the player
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let isOurs = action.request.url?.host() == Self.address?.host() || action.request.url?.scheme == "about"
        return action.targetFrame?.isMainFrame == true && !isOurs ? .cancel : .allow
    }

    /// The system takes the memory back while the app is away
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let translation { show(translation) }
    }
}

// MARK: - View

struct EmbeddedPlayerView: View {

    @Bindable var player: EmbeddedPlayer

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height

    @State private var isChoosing = false

    var body: some View {
        // on its side, the phone shows nothing but the video
        let isWide = height == .compact
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        NavigationStack {
            layout {
                if isWide {
                    VStack(spacing: Waywatch.Space.x4) {
                        closeButton
                        // a third button would be under the Dynamic Island
                        TalkMenu(type: player.sitting.item.type, notes: notes, onNote: player.writeNote, onComments: player.readComments)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .environment(\.colorScheme, .dark)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Waywatch.Space.x4)
                }
                WebPage(view: player.page)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { status }
                    // the rest shares what the video leaves
                    .layoutPriority(1)
                if isWide { Color.black } else { details }
            }
            .background { if isWide { Color.black } }
            .ignoresSafeArea(edges: isWide ? .all : [])
            .navigationTitle(player.sitting.item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { closeButton }
            }
            .toolbarVisibility(isWide ? .hidden : .automatic, for: .navigationBar)
        }
        .persistentSystemOverlays(isWide ? .hidden : .automatic)
        .sheet(item: $player.noting, onDismiss: player.goOn) { place in
            NoteSheet(item: player.sitting.item, place: place, notes: notes, onOpen: player.open)
        }
        .sheet(item: $player.commenting, onDismiss: player.goOn) { CommentsSheet(item: player.sitting.item, place: $0) }
    }

    /// The sitting doesn't tell when the episode changes, the player does
    private var notes: [Note] { player.sitting.item.notes(among: player.sitting.episodes)[player.episode.id] ?? [] }

    private var noteButton: some View {
        Button(notes.buttonTitle, systemImage: notes.buttonIcon) { player.writeNote() }
    }

    private var commentsButton: some View { CommentsButton(type: player.sitting.item.type) { player.readComments() } }

    private var closeButton: some View {
        Button("Close", systemImage: "xmark", role: .close) {
            player.close()
            dismiss()
        }
    }

    @ViewBuilder
    private var status: some View {
        if let failure = player.failure {
            Button {
                player.load()
            } label: {
                Label(failure, systemImage: "arrow.clockwise")
            }
            .foregroundStyle(.white)
            .padding()
        } else if player.translations?.isEmpty == true {
            Text("Nobody has translated this episode yet.")
                .foregroundStyle(.white)
        } else if player.translations == nil {
            ProgressView()
                .tint(.white)
        }
    }

    private var details: some View {
        List {
            Section {
                EpisodeBar(sitting: player.sitting, episode: player.episode, isChoosing: $isChoosing) { player.play($0) }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .tint(.primary)
                    // otherwise the line below begins under the name of the episode
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                if let translations = player.translations, let translation = player.translation {
                    Picker("Translation", selection: Binding { translation } set: { player.choose($0) }) {
                        Section("Dubbed") {
                            ForEach(translations.filter { !$0.isSubtitles }) { Text($0.title).tag($0) }
                        }
                        Section("Subtitles") {
                            ForEach(translations.filter(\.isSubtitles)) { Text($0.title).tag($0) }
                        }
                    }
                } else if player.translations == nil {
                    // keeps its place while the next episode is loading
                    LabeledContent("Translation") {}
                }
                noteButton
                    .badge(notes.count)
                commentsButton
            } footer: {
                Text("The video and the adverts before it come from Kodik.")
            }
        }
    }
}

/// The page belongs to the player: it goes on while the phone is being turned
private struct WebPage: UIViewRepresentable {

    let view: WKWebView

    func makeUIView(context: Context) -> WKWebView { view }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
