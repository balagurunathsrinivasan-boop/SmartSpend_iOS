import SwiftUI

@main
struct SmartSpendApp: App {
    @StateObject private var viewModel = SmartSpendViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
                .task {
                    await viewModel.load()
                }
        }
    }
}

