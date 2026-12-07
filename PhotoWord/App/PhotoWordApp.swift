import SwiftUI

@main
struct PhotoWordApp: App {
    @StateObject private var store = Store.shared

    init() {
        CutoutService.shared.prepare()
        ClassifierService.shared.prepare()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.light)
        }
    }
}
