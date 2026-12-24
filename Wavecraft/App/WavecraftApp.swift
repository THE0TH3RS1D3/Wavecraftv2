import SwiftUI

@main
@MainActor
struct WavecraftApp: App {
    @State private var store: EditorStore

    init() {
        let project = SessionStorage.load() ?? DemoProject.make()
        _store = State(initialValue: EditorStore(project: project))
    }

    var body: some Scene {
        WindowGroup {
            EditorScreen(store: store)
                .preferredColorScheme(.dark)
        }
    }
}
