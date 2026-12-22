import SwiftUI

struct RankedView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Nothing ranked yet", systemImage: "list.number")
                .navigationTitle("Ranked")
        }
    }
}
