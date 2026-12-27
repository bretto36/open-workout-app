import OpenWorkoutKit
import SwiftData
import SwiftUI

@main
struct OpenWorkoutApp: App {
    @State private var store: Result<Store, Error>

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        _store = State(initialValue: Result {
            let store = try Store()
            #if DEBUG
            if arguments.contains("--reset") { try store.deleteEverything() }
            #endif
            return store
        })
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let store):
                RootView().environment(store)
            case .failure(let error):
                ContentUnavailableView("Your workouts could not be opened", systemImage: "exclamationmark.triangle",
                                       description: Text("Nothing was deleted. Close the app and try again.\n\n\(error.localizedDescription)"))
            }
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var importing = ImportFlow()

    var body: some View {
        @Bindable var store = store
        TabView {
            Tab("Today", systemImage: "figure.strengthtraining.traditional") { TodayView() }
            Tab("Plan", systemImage: "calendar") { PlanView() }
            Tab("History", systemImage: "clock.arrow.circlepath") { HistoryView() }
        }
        .environment(importing)
        .importFlow(importing)
        .fullScreenCover(isPresented: $store.isPlaying) { PlayerView() }
        .alert("Something went wrong", isPresented: Binding { store.problem != nil } set: { if !$0 { store.problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(store.problem ?? "")
        }
        .onOpenURL { importing.open($0, store: store) }
        .onChange(of: scenePhase) { if scenePhase == .active { store.tick() } }
        .onAppear {
            #if DEBUG
            if let text = ProcessInfo.processInfo.environment["IMPORT_TEXT"] { importing.check(Data(text.utf8), store: store) }
            #endif
        }
    }
}
