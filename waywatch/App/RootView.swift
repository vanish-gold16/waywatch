//
//  RootView.swift
//  waywatch
//
//  Three tabs: what to pick next, what the user already has, and search
//
import SwiftData
import SwiftUI

struct RootView: View {

    @State private var selectedTab: AppTab = .home
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView()
            }
            Tab("Library", systemImage: "books.vertical", value: .library) {
                LibraryView()
            }
            Tab(value: .search, role: .search) {
                SearchView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // a movie or a book sent from another app
        .onOpenURL { url in
            guard url.isFileURL else { return }
            selectedTab = .library
            Inbox.open(url)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                ChapterDownloads.shared.queue.appDidBecomeActive()
                EpisodeDownloads.shared.queue.appDidBecomeActive()
                VideoImports.shared.queue.appDidBecomeActive()
            case .background:
                ChapterDownloads.shared.queue.appDidEnterBackground()
                EpisodeDownloads.shared.queue.appDidEnterBackground()
                VideoImports.shared.queue.appDidEnterBackground()
                Inbox.tidy()
            default: break
            }
        }
    }
}

enum AppTab: Hashable {
    case home, library, search
}

#Preview {
    RootView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}
