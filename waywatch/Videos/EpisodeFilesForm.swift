//
//  EpisodeFilesForm.swift
//  waywatch
//
//  Which episodes are these? The names of the files usually tell, and what they don't is set by hand
//
import SwiftData
import SwiftUI

extension View {

    /// Lets the user pick videos and say which episodes of this work they are
    func addsEpisodes(to item: LibraryItem?, isPicking: Binding<Bool>) -> some View {
        modifier(AddsEpisodes(item: item, isPicking: isPicking))
    }
}

private struct AddsEpisodes: ViewModifier {

    let item: LibraryItem?
    @Binding var isPicking: Bool

    @State private var picked: PickedFiles?
    @State private var failure: String?

    private struct PickedFiles: Identifiable {
        let id = UUID()
        let urls: [URL]
    }

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPicking, allowedContentTypes: VideoDraft.types, allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): picked = PickedFiles(urls: urls)
                case .failure(let error): failure = error.localizedDescription
                }
            }
            .sheet(item: $picked) { files in
                if let item {
                    NavigationStack {
                        EpisodeFilesForm(media: item.media, urls: files.urls) { picked = nil }
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button(role: .cancel) { picked = nil }
                                }
                            }
                    }
                }
            }
            .fileFailure($failure)
    }
}

struct EpisodeFilesForm: View {

    let media: Media
    let urls: [URL]
    /// The files are on their way
    let onAdd: () -> Void

    @Environment(\.modelContext) private var modelContext

    /// nil until they are looked into
    @State private var files: [VideoDraft]?
    @State private var refused: [Refusal] = []
    /// Episodes in every season, or the only number of an anime
    @State private var counts: [Int] = []
    @State private var season = 1
    @State private var corrected: [URL: Episode] = [:]
    @State private var isReplacing = false

    private struct Refusal: Identifiable {
        let id: URL
        let reason: String
    }

    private var isAnime: Bool { media.type == .anime }

    var body: some View {
        let files = files ?? []
        let guess = EpisodeGuess(names: files.map(\.fileName), isAnime: isAnime, counts: counts, season: season)
        let pairs = zip(files, guess.episodes).map { (draft: $0, episode: corrected[$0.id] ?? $1) }
        let repeated = Dictionary(grouping: pairs, by: \.episode).filter { $0.value.count > 1 }
        let replaced = pairs.map(\.episode).filter(hasFile)

        List {
            if self.files == nil {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
            if guess.isSeasonOpen {
                Section {
                    Stepper("Season \(season)", value: $season, in: 1...counts.count)
                        .monospacedDigit()
                } footer: {
                    Text("The names of the files don’t say which season it is.")
                }
            }
            if !files.isEmpty {
                Section {
                    ForEach(pairs, id: \.draft.id) { file, episode in
                        NavigationLink {
                            EpisodeChoice(counts: counts, isAnime: isAnime, episode: episode) { corrected[file.id] = $0 }
                        } label: {
                            row(for: file, as: episode, isRepeated: repeated[episode] != nil)
                        }
                        .swipeActions {
                            // without the last one there is nothing to add
                            if files.count > 1 {
                                Button("Leave Out", systemImage: "minus.circle", role: .destructive) { leaveOut(file) }
                            }
                        }
                    }
                } footer: {
                    Text("Tap an episode if the number is wrong.")
                }
            }
            if !refused.isEmpty {
                Section("Can’t Be Added") {
                    ForEach(refused) { file in
                        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
                            Text(file.id.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(file.reason)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(urls.count == 1 ? "Which Episode Is It?" : "Which Episodes Are They?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) { if replaced.isEmpty { add(pairs) } else { isReplacing = true } }
                    .disabled(files.isEmpty || !repeated.isEmpty)
                    .confirmationDialog("Replace the \(replaced.count == 1 ? "file of \(replaced[0].title)" : "files of \(replaced.count) episodes")?",
                                        isPresented: $isReplacing, titleVisibility: .visible) {
                        Button("Replace", role: .destructive) { add(pairs) }
                    } message: {
                        Text("What is there now will be deleted, and the app can’t download it again.")
                    }
            }
        }
        .task { await look() }
    }

    private func row(for file: VideoDraft, as episode: Episode, isRepeated: Bool) -> some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            Text(episode.title)
                .font(.headline)
            Text(file.fileName)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if isRepeated {
                remark("Two files for one episode")
            } else if hasFile(episode) {
                remark("Replaces the file it has now")
            }
            if file.facts?.isSoundLost == true { remark("iPhone can’t play the sound of this file") }
        }
    }

    private func remark(_ text: String) -> some View {
        // a label would pull the line between the rows to its text
        Text("\(Image(systemName: "exclamationmark.triangle")) \(text)")
            .font(.subheadline)
            .foregroundStyle(.orange)
    }

    // MARK: - Files

    private func hasFile(_ episode: Episode) -> Bool {
        VideoStore.shared.file(of: VideoPlace(work: media.id, episode: episode.id)) != nil
    }

    private func look() async {
        let item = modelContext.libraryItem(for: media)
        if files == nil {
            learn(item?.episodeCounts ?? [], of: item)
            var good: [VideoDraft] = []
            for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                do {
                    good.append(try await VideoDraft(url))
                } catch {
                    refused.append(Refusal(id: url, reason: error.localizedDescription))
                }
            }
            files = good
        }

        // The numbers become better when it is known how long the seasons are. The list of episodes stops
        // the question, and after it everything comes back here
        guard counts.isEmpty, let length = try? await Catalog.length(of: media) else { return }
        if let item { modelContext.setLength(length, of: item) }
        learn(length.episodeCounts(of: media.type), of: item)
    }

    private func learn(_ counts: [Int], of item: LibraryItem?) {
        self.counts = counts
        // the season where the user is. After all of them everything begins anew
        if let item, !isAnime, item.status != .completed, item.progress > 0 {
            season = EpisodeGuess.place(of: item.progress + 1, in: counts).season
        }
    }

    private func leaveOut(_ file: VideoDraft) {
        file.discard()
        files?.removeAll { $0.id == file.id }
    }

    private func add(_ pairs: [(draft: VideoDraft, episode: Episode)]) {
        modelContext.give(pairs, to: media)
        onAdd()
    }
}

/// All the episodes there are, to say which one the file is
struct EpisodeChoice: View {

    let counts: [Int]
    let isAnime: Bool
    let episode: Episode
    /// Those that can't be chosen: they have files
    var taken: [Episode] = []
    let onChoose: (Episode) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if isAnime {
                    rows(in: nil, count: counts.first ?? 50)
                } else {
                    ForEach(1...max(counts.isEmpty ? 10 : counts.count, episode.season ?? 1), id: \.self) { season in
                        Section("Season \(season)") {
                            rows(in: season, count: counts.indices.contains(season - 1) ? counts[season - 1] : 30)
                        }
                    }
                    Section("Specials") { rows(in: 0, count: 20) }
                }
            }
            .onAppear { proxy.scrollTo(episode.id, anchor: .center) }
        }
        .navigationTitle("Episode")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The catalog can be behind the files
    private func rows(in season: Int?, count: Int) -> some View {
        let last = season == episode.season ? max(count, Int(episode.number)) : count
        return ForEach((1...max(1, last)).map { Episode(season: season, number: $0) }) { other in
            Button {
                onChoose(other)
                dismiss()
            } label: {
                HStack {
                    Text(other.titleInSeason)
                        .foregroundStyle(taken.contains(other) ? Color.secondary : .primary)
                    Spacer()
                    if other == episode {
                        Image(systemName: "checkmark")
                            .accessibilityLabel("Chosen")
                    } else if taken.contains(other) {
                        Text("Has a file")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(taken.contains(other))
        }
    }
}
