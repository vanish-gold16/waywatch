import SwiftData
import SwiftUI

@main struct WaywatchApp: App {

    private let container: ModelContainer

    init() {
        LibraryCopy.makeIfNeeded(of: ModelConfiguration().url)
        do {
            container = try ModelContainer(for: LibraryItem.self)
        } catch {
            fatalError("Could not open the library: \(error)")
        }
        container.mainContext.repairStatuses()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // the interface is in English, so numbers and dates are too
                .environment(\.locale, .interface)
        }
        .modelContainer(container)
    }
}
