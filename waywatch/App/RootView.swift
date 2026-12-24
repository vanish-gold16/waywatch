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
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Downloads.shared.appDidBecomeActive()
            case .background: Downloads.shared.appDidEnterBackground()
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
