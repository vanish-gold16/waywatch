//
//  RootView.swift
//  waywatch
//
//  Three tabs: what to pick next, everything already touched, and search
//
import SwiftData
import SwiftUI

struct RootView: View {

    @State private var selectedTab: AppTab = .home

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView()
            }
            Tab("Ranked", systemImage: "list.number", value: .ranked) {
                RankedView()
            }
            Tab(value: .search, role: .search) {
                SearchView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

enum AppTab: Hashable {
    case home, ranked, search
}

#Preview {
    RootView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}
