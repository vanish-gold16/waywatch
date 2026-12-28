//
//  MediaDetailView.swift
//  waywatch
//
//  Everything about one work. Looks the same whether or not it is in the library
//
import SwiftData
import SwiftUI

struct MediaDetailView: View {

    let media: Media

    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    /// works with this id; there can be several, since every source counts from one
    @Query private var sameId: [LibraryItem]

    /// The work with what the search has left out
    @State private var details: Media?
    @State private var credits: [Credit] = []
    @State private var isLoadingPeople = false
    @State private var peopleFailure: String?
    @State private var isRating = false
    @State private var isLogging = false
    @State private var isRemoving = false
    @State private var isLinking = false
    @State private var reading: ReadingStart?
    @State private var isReadingBook = false
    @State private var isPickingFiles = false
    @State private var isBringingFile = false
    @State private var lists = SiteLists()
    /// The record or its files have turned out to be of another work, and the screen turns into its screen
    @State private var successor: Media?
    @State private var pair: Merge?

    init(media: Media) {
        self.media = media
        let sourceId = media.sourceId
        _sameId = Query(filter: #Predicate<LibraryItem> { $0.sourceId == sourceId })
    }

    private var item: LibraryItem? { sameId.first { $0.type == media.type } }

    var body: some View {
        if let next = successor ?? Successors.shared[media] { MediaDetailView(media: next) } else { content }
    }

    private var content: some View {
        let step = item?.nextStep(in: lists)
        return List {
            header(step)
            TwinSection(media: media, item: item, pair: $pair, onLink: turn)
            if let item, Reading.isAvailable(for: media.type), let site = ReadingSite(for: media.type) {
                if step?.isFind != true { ReadingSection(item: item, site: site, isMatching: lists.isMatching, onFind: find) }
            }
            if let item, Watching.isAvailable(for: media.type), step?.isFind != true {
                WatchingSection(item: item, isMatching: lists.isMatching, onFind: find)
            }
            if let item, media.type == .book {
                BookSection(item: item, offersFile: step?.isAddFiles != true, isBusy: isBringingFile, isPicking: $isPickingFiles, isLinking: $isLinking)
            }
            if let item, media.type == .movie {
                VideoSection(item: item, offersFile: step?.isAddFiles != true, isBusy: isBringingFile, isPicking: $isPickingFiles, isLinking: $isLinking)
            }
            if let item, media.type.hasEpisodes {
                EpisodeFilesSection(item: item, offersFiles: step?.isAddFiles != true, isPicking: $isPickingFiles, onMove: turn)
            }
            if let item { NotesSection(item: item) }
            if let item {
                ProgressSection(item: item, offersLog: step?.isLogTime != true, isLogging: $isLogging)
            }
            if let item, let score = item.score {
                scoreSection(score, marks: item.marks)
            }
            if let overview = (details ?? media).overview.nonEmpty {
                Section("About") { Text(overview) }
            }
            PeopleSection(type: media.type, credits: credits, isLoading: isLoadingPeople, failure: peopleFailure) {
                Task { await loadPeople() }
            }
            facts
        }
        // the menu that has added the work isn't there any more to say so
        .sensoryFeedback(.success, trigger: item == nil) { wasNew, isNew in wasNew && !isNew }
        .sensoryFeedback(.success, trigger: item?.sessions?.count) { old, new in old != nil && new != nil }
        .navigationTitle(media.name)
        .navigationBarTitleDisplayMode(.inline)
        // the name is already in the header; the title stays for the back button's menu
        .toolbar(removing: .title)
        .toolbar {
            if item != nil {
                Menu("More", systemImage: "ellipsis") {
                    Button("Remove from Library", systemImage: "trash", role: .destructive) {
                        if item?.asksBeforeRemoval == true {
                            isRemoving = true
                        } else {
                            modelContext.removeFromLibrary(media)
                        }
                    }
                }
                .removalDialog(for: item, isPresented: $isRemoving)
            }
        }
        .task(id: item?.persistentModelID) {
            await loadDetails()
            await loadLength()
        }
        .task { await loadPeople() }
        .task(id: lists.source(for: item)) { await lists.load(for: item) }
        .task(id: lists.isMatching) {
            if lists.isMatching, let item { isLinking = await !lists.match(item, in: modelContext) }
        }
        .addsOwnFiles(to: item, of: media.type, isPicking: $isPickingFiles, isBusy: $isBringingFile)
        .sheet(isPresented: $isRating) {
            RatingSheet(media: media, marks: item?.marks ?? [], finishes: item == nil || item?.status == .planned)
        }
        .sheet(isPresented: $isLogging) {
            if let item { LogSheet(item: item) }
        }
        .sheet(isPresented: $isLinking) {
            if let item {
                if let site = ReadingSite(for: media.type) {
                    LinkSheet(item: item, site: site)
                } else if media.type == .movie || media.type == .book {
                    WorkSheet(.item(item), onChoose: turn)
                } else {
                    ReleaseSheet(item: item)
                }
            }
        }
        .sheet(item: $pair) { MergeSheet(pair: $0, onMerge: turn) }
        .fullScreenCover(item: $reading) { start in
            if let item, let link = item.readingLink { ReaderView(item: item, link: link, start: start) }
        }
        .fullScreenCover(isPresented: $isReadingBook) {
            if let item, let file = item.bookURL { BookReaderView(item: item, file: file) }
        }
    }

    private func turn(to media: Media) {
        if media.id != self.media.id { successor = media }
    }

    /// Only books need it. In the library they keep what was found, and nobody is asked again
    private func loadDetails() async {
        guard media.overview.isEmpty else { return }
        if details == nil { details = try? await Catalog.details(of: media) }
        guard let details, details != media, let item else { return }
        item.overview = details.overview
        item.poster = details.poster
        modelContext.saveNow()
    }

    /// Search results come without the length, so it is asked for once the work is in the library
    private func loadLength() async {
        guard let item, item.needsLength else { return }
        // nobody waits for it, and the next opening tries again
        guard let length = try? await Catalog.length(of: media), !Task.isCancelled, item.needsLength else { return }
        modelContext.setLength(length, of: item)
    }

    /// Most sources answer at once, but Comic Vine needs about five seconds, and that has to be seen
    private func loadPeople() async {
        guard credits.isEmpty else { return }
        peopleFailure = nil
        let notice = Task {
            try await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { isLoadingPeople = true }
        }
        defer {
            notice.cancel()
            isLoadingPeople = false
        }
        do {
            credits = try await Catalog.credits(of: media)
        } catch SourceError.badStatus(404) {
            // the source has no such page, and asking again won't make one
        } catch URLError.notConnectedToInternet {
            // the library works without the internet too, and doesn't have to complain on every screen
        } catch {
            if !Task.isCancelled { peopleFailure = error.localizedDescription }
        }
    }

    // MARK: - The big button

    private func perform(_ step: NextStep, for item: LibraryItem) {
        switch step {
        case .watch(let episode, let second, let episodes, isOwnFile: true): modelContext.playFile(episode, at: second, in: episodes, of: item)
        case .watch(let episode, let second, let episodes, isOwnFile: false):
            Watching.play(episode, at: second, in: episodes, of: item, context: modelContext)
        case .read(let start): reading = start
        case .readBook: isReadingBook = true
        case .find: find()
        case .addFiles: isPickingFiles = true
        case .retry: lists.attempt += 1
        case .listen(let address): openURL(address)
        case .startPlaying: modelContext.setStatus(.progress, of: media)
        case .logTime: isLogging = true
        case .bring, .wait, .caughtUp: break
        }
    }

    private func find() { if lists.wasLinked { isLinking = true } else { lists.isMatching = true } }

    // MARK: - Header

    private func header(_ step: NextStep?) -> some View {
        Section {
            VStack(spacing: Waywatch.Space.x4) {
                PosterView(media: pictured, height: 260, cornerRadius: Waywatch.Radius.md)
                    .shadow(radius: 12, y: 6)
                VStack(spacing: Waywatch.Space.x1) {
                    Text(media.name)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    MediaMeta(media: media)
                }
                VStack(spacing: Waywatch.Space.x3) {
                    if let item {
                        if let step {
                            StartButton(item: item, step: step, isBusy: lists.isMatching || isBringingFile) { perform(step, for: item) }
                        }
                    } else {
                        StatusMenu(media: media, status: nil) {
                            Label("Add to Library", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                    }
                    // side by side they have no room for large text
                    let row = typeSize < .xxLarge ? AnyLayout(HStackLayout(spacing: Waywatch.Space.x3)) : AnyLayout(VStackLayout(spacing: Waywatch.Space.x3))
                    row {
                        if let item { statusButton(item.status) }
                        Button {
                            isRating = true
                        } label: {
                            Label(item?.score == nil ? "Rate" : "Edit Score", systemImage: "slider.horizontal.3")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.glass)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .controlSize(.large)
                // a list draws label icons in the accent color, invisible on an accent button
                .labelStyle(.titleAndIcon)
            }
            .frame(maxWidth: .infinity)
            // the row clips the poster's shadow and the glass without some air around them
            .padding(Waywatch.Space.x3)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    /// The cover of a book can come later, from its page in the catalog or out of the user's file
    private var pictured: Media {
        var media = details ?? media
        media.poster = item?.media.poster ?? media.poster
        return media
    }

    private func statusButton(_ status: LibraryStatus) -> some View {
        StatusMenu(media: media, status: status) {
            Label {
                Text(status.title(for: media.type))
            } icon: {
                Image(systemName: status.icon)
                    .foregroundStyle(status.color)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Sections

    private func scoreSection(_ score: Double, marks: [Int]) -> some View {
        Section("My Score") {
            ScoreHeadline(score: score)
            ForEach(Array(zip(media.type.scoreCard.craft, marks)), id: \.0) { criterion, mark in
                LabeledContent(criterion.title, value: mark, format: .number)
            }
            if let impression = marks.last {
                LabeledContent(media.type.scoreCard.impression.title) {
                    Text("\(impression)  ×\(ScoreCard.multiplier(for: impression), format: .multiplier)")
                }
            }
        }
        .monospacedDigit()
    }

    /// The author has a row of their own above, with a photo. Of the two artists of one album only
    /// the first is there, and then both names stay
    private func isAbove(_ creator: String) -> Bool {
        credits.map(\.person.name).joined(separator: " ").words == creator.words
    }

    private var facts: some View {
        Section("Details") {
            LabeledContent("Type", value: media.type.title)
            if let creator = media.creator, !isAbove(creator) { LabeledContent(media.type.creatorTitle, value: creator) }
            if let year = media.year { LabeledContent("Year", value: String(year)) }
            if !media.genres.isEmpty {
                LabeledContent("Genres", value: media.genres.joined(separator: ", "))
            }
            if let addedAt = item?.addedAt {
                LabeledContent("Added", value: addedAt.formatted(.dateTime.day().month().year().locale(.interface)))
            }
            if let source = media.sourceName, let address = media.sourceURL {
                Link(destination: address) { Label("Open in \(source)", systemImage: "arrow.up.right") }
            }
        }
    }
}

private extension MediaType {
    /// Who `Media.creator` is
    var creatorTitle: String {
        switch self {
        case .comic: "Publisher"
        case .book: "Author"
        case .album, .movie, .show, .anime, .manga, .game: "Artist"
        }
    }
}

/// "73 of 100, Excellent"
struct ScoreHeadline: View {

    let score: Double

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(score, format: .score)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .contentTransition(.numericText(value: score))
            Text("/ 100")
                .foregroundStyle(.secondary)
            Spacer()
            Text(ScoreCard.verdict(for: score))
                .font(.headline)
                .foregroundStyle(.tint)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
    /// "1.44"
    static var multiplier: Self { .number.precision(.fractionLength(2)).locale(.interface) }
}

#Preview {
    NavigationStack {
        MediaDetailView(media: Media.samples[0])
    }
    .modelContainer(for: LibraryItem.self, inMemory: true)
}
