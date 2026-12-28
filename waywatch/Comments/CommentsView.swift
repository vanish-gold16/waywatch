//
//  CommentsView.swift
//  waywatch
//
//  Comments about a title, a chapter or an episode. Answers stay closed until they are asked for, and so do
//  spoilers and people's pictures.
//
//  Both players show it without the surroundings of the app, like `NoteSheet`
//
import SwiftUI

/// Over the reader, a player or a list
struct CommentsSheet: View {

    let item: LibraryItem
    let place: CommentPlace

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CommentsView(item: item, place: place)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", role: .close) { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        // glass over a white page of manga is too light for a long text
        .presentationBackground(Color(.systemBackground))
    }
}

/// Looks the same everywhere, and isn't there for the types that nobody talks about
struct CommentsButton: View {

    let type: MediaType
    var title = "Comments"
    let action: () -> Void

    var body: some View {
        if Comments.isAvailable(for: type) { Button(title, systemImage: Comments.icon, action: action) }
    }
}

/// A note and the comments under one button: a phone on its side has no room for two
struct TalkMenu: View {

    let type: MediaType
    let notes: [Note]
    let onNote: () -> Void
    let onComments: () -> Void

    var body: some View {
        if Comments.isAvailable(for: type) {
            Menu("Notes and Comments", systemImage: "ellipsis.bubble") {
                Group {
                    noteButton
                    CommentsButton(type: type, action: onComments)
                }
                .labelStyle(.titleAndIcon)
            }
        } else {
            noteButton
        }
    }

    private var noteButton: some View { Button(notes.buttonTitle, systemImage: notes.buttonIcon, action: onNote) }
}

/// On the screen of a work
struct CommentsLink: View {

    let item: LibraryItem

    var body: some View {
        if Comments.isAvailable(for: item.type) {
            NavigationLink { CommentsView(item: item, place: .work) } label: { Label("Comments", systemImage: Comments.icon) }
        }
    }
}

struct CommentsView: View {

    let item: LibraryItem
    let place: CommentPlace

    @AppStorage(CommentOrder.key) private var order = CommentOrder.popular

    @State private var talk = Talk()
    /// Of a chapter that is open in the middle: only what is under this page. The rest can tell what happens next
    @State private var isOnlyPage = true
    /// Threads with their answers on the screen
    @State private var unfolded: Set<CommentThread.ID> = []
    /// Of every comment, the spoilers that have been touched
    @State private var spoilers: [Comment.ID: Set<Int>] = [:]

    var body: some View {
        List {
            if let page = place.page {
                Picker("About", selection: $isOnlyPage) {
                    Text("Page \(page)").tag(true)
                    Text("Whole Chapter").tag(false)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
            }
            ForEach(talk.threads) { thread in
                row(for: thread.first)
                    .listRowSeparator(thread.replies.isEmpty ? .automatic : .hidden, edges: .bottom)
                if !thread.replies.isEmpty {
                    let isUnfolded = unfolded.contains(thread.id)
                    // above the answers, because there can be hundreds of them
                    Button {
                        withAnimation { unfolded.formSymmetricDifference([thread.id]) }
                    } label: {
                        Label(isUnfolded ? "Hide Replies" : thread.replies.count == 1 ? "1 Reply" : "\(thread.replies.count) Replies",
                              systemImage: isUnfolded ? "chevron.up" : "chevron.down")
                            // the whole row, not the words alone
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                    .labelIconToTitleSpacing(Waywatch.Space.x2)
                    .listRowSeparator(.hidden, edges: .top)
                    .listRowSeparator(isUnfolded ? .hidden : .automatic, edges: .bottom)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    if isUnfolded {
                        ForEach(thread.replies) { reply in
                            row(for: reply)
                                .listRowSeparator(.hidden, edges: .top)
                                .listRowSeparator(reply.id == thread.replies.last?.id ? .automatic : .hidden, edges: .bottom)
                        }
                    }
                }
            }
            if let failure = talk.failure {
                Button("\(failure) Try again", systemImage: "arrow.clockwise") { Task { await talk.loadMore() } }
            } else if talk.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    // a new one for every part: the same one would appear only once
                    .id(talk.nextPart)
                    .onAppear { Task { await talk.loadMore() } }
            }
        }
        .listStyle(.plain)
        .monospacedDigit()
        .overlay {
            if talk.threads.isEmpty, !talk.hasMore, talk.failure == nil {
                ContentUnavailableView("No comments", systemImage: "bubble")
            }
        }
        .navigationTitle(place.title)
        .navigationSubtitle(item.type == .manga ? "MangaLib" : "AnimeLib")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Order", systemImage: "arrow.up.arrow.down") {
                    Picker("Order", selection: $order) {
                        ForEach(CommentOrder.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            }
        }
        .refreshable { await talk.refresh() }
        .task(id: request) { await talk.open(place, of: item, for: request) }
    }

    private var request: Talk.Request { Talk.Request(page: isOnlyPage ? place.page : nil, order: order) }

    private func row(for comment: Comment) -> some View {
        CommentRow(comment: comment, showsPage: item.type == .manga && request.page == nil,
                   open: Binding { spoilers[comment.id] ?? [] } set: { spoilers[comment.id] = $0 })
    }
}

/// The comments that are here already, and the way to the next ones
@Observable
private final class Talk {

    /// What is being shown; another value loads everything anew
    struct Request: Hashable {
        let page: Int?
        let order: CommentOrder
    }

    private(set) var threads: [CommentThread] = []
    private(set) var hasMore = true
    private(set) var failure: String?
    private(set) var nextPart = 1

    @ObservationIgnored private var request: Request?
    @ObservationIgnored private var search: (() async throws -> CommentQuestion)?
    @ObservationIgnored private var question: CommentQuestion?
    /// The answer to an old question can come after the new one is asked
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var isLoading = false

    func open(_ place: CommentPlace, of item: LibraryItem, for request: Request) async {
        // the user is back from another tab, and everything is still here
        guard request != self.request || threads.isEmpty else { return }
        self.request = request
        search = { CommentQuestion(topic: try await item.commentTopic(of: place), page: request.page, order: request.order) }
        question = nil
        clear()
        await loadMore()
    }

    func refresh() async {
        if let question { CommentsClient.forget(question) }
        clear()
        await loadMore()
    }

    func loadMore() async {
        guard !isLoading, hasMore, let search else { return }
        isLoading = true
        failure = nil
        let turn = turn
        do {
            let question = if let question { question } else { try await search() }
            let part = try await CommentsClient.part(nextPart, of: question)
            guard turn == self.turn else { return }
            self.question = question
            // a new comment moves the others down, and the last one comes again in the next part
            threads = (threads + part.threads).unique { $0.id }
            hasMore = part.hasMore
            nextPart += 1
        } catch {
            guard turn == self.turn else { return }
            // the sheet is gone or shows something else
            if !Task.isCancelled { failure = error.localizedDescription }
        }
        isLoading = false
    }

    private func clear() {
        turn += 1
        isLoading = false
        threads = []
        hasMore = true
        failure = nil
        nextPart = 1
    }
}

// MARK: - One comment

private struct CommentRow: View {

    let comment: Comment
    let showsPage: Bool
    @Binding var open: Set<Int>

    /// Further answers go one under another: a phone is narrow, and talks can be thirty answers deep
    private static let deepest = 3

    var body: some View {
        HStack(spacing: Waywatch.Space.x3) {
            if comment.depth > 0 {
                Capsule()
                    .fill(.quaternary)
                    .frame(width: 2)
                    .padding(.leading, CGFloat(min(comment.depth, Self.deepest) - 1) * Waywatch.Space.x3)
            }
            VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                header
                ForEach(Array(comment.text.blocks.enumerated()), id: \.offset) { block(for: $1) }
                votes
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // otherwise the line begins under the number of likes
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = comment.text.plain }
        }
        .environment(\.openURL, OpenURLAction { link in
            guard let spoiler = CommentText.spoiler(behind: link) else { return .systemAction }
            open.insert(spoiler)
            return .handled
        })
    }

    private var header: some View {
        VStack(alignment: .leading) {
            HStack(alignment: .firstTextBaseline) {
                Text(comment.author)
                    .fontWeight(.semibold)
                Text(comment.date.formatted(.dateTime.day().month().year().locale(.interface)))
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
                if showsPage, comment.depth == 0, let page = comment.page {
                    Spacer()
                    Text("Page \(page)")
                        .foregroundStyle(.secondary)
                        .layoutPriority(1)
                }
            }
            if let addressee = comment.addressee {
                Label(addressee, systemImage: "arrowshape.turn.up.left")
                    .labelIconToTitleSpacing(Waywatch.Space.x1)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("In reply to \(addressee)")
            }
        }
        .font(.subheadline)
        .lineLimit(1)
    }

    @ViewBuilder
    private func block(for block: CommentText.Block) -> some View {
        switch block {
        case .words(let runs, let isQuote):
            Text(comment.text.attributed(runs, open: open))
                .foregroundStyle(isQuote ? .secondary : .primary)
                .padding(.leading, isQuote ? Waywatch.Space.x3 : 0)
                .overlay(alignment: .leading) {
                    if isQuote { Capsule().fill(.tint).frame(width: 2) }
                }
        case .picture(let picture):
            if let spoiler = picture.spoiler, !open.contains(spoiler) {
                Button(comment.text.label(of: spoiler), systemImage: "eye.slash") { open.insert(spoiler) }
                    .buttonStyle(.bordered)
            } else {
                CommentPicture(picture: picture)
            }
        }
    }

    @ViewBuilder
    private var votes: some View {
        if comment.likes > 0 || comment.dislikes > 0 {
            HStack(spacing: Waywatch.Space.x3) {
                Label(comment.likes.formatted(.number.locale(.interface)), systemImage: "hand.thumbsup")
                    .accessibilityLabel(comment.likes == 1 ? "1 like" : "\(comment.likes) likes")
                if comment.dislikes > 0 {
                    Label(comment.dislikes.formatted(.number.locale(.interface)), systemImage: "hand.thumbsdown")
                        .accessibilityLabel(comment.dislikes == 1 ? "1 dislike" : "\(comment.dislikes) dislikes")
                }
            }
            .labelIconToTitleSpacing(Waywatch.Space.x1)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// Stickers are the site's own. Everything else can be anything, so it waits for a touch
private struct CommentPicture: View {

    let picture: CommentText.Picture

    @State private var image: UIImage?
    @State private var isWanted = false
    @State private var hasFailed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: Waywatch.Radius.sm))
                    .frame(maxWidth: picture.isSticker ? 120 : .infinity, maxHeight: picture.isSticker ? 120 : 400, alignment: .leading)
                    .accessibilityLabel(picture.isSticker ? "Sticker" : "Picture")
            } else if hasFailed {
                Label("The picture didn't open", systemImage: "photo.badge.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if picture.isSticker || isWanted {
                ProgressView()
                    .frame(width: 120, height: 120)
            } else {
                Button("Show Picture", systemImage: "photo") { isWanted = true }
                    .buttonStyle(.bordered)
            }
        }
        .task(id: isWanted) {
            guard image == nil, picture.isSticker || isWanted else { return }
            do {
                image = UIImage(data: try await CommentPictures.load(picture.url))
                hasFailed = image == nil
            } catch {
                if !Task.isCancelled { hasFailed = true }
            }
        }
    }
}
