import SwiftUI

struct SearchView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Search", systemImage: "magnifyingglass")
                .navigationTitle("Search")
        }
    }
}
