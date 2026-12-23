//
//  RootView.swift
//  waywatch
//
//  Four tabs: what to pick next, everything already touched, where the time went, and search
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
            Tab("Stats", systemImage: "chart.bar.xaxis", value: .stats) {
                StatsView()
            }
            Tab(value: .search, role: .search) {
                SearchView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

enum AppTab: Hashable {
    case home, ranked, stats, search
}

#Preview {
    RootView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}
