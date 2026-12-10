import SwiftUI

@main
struct NovaMetronomeApp: App {
    @State private var audio = AudioController()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.applyUIKitAppearance()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(audio)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            // Igual que OnDisappearing en MAUI: al salir de la app se detiene.
            if phase == .background { audio.stop() }
        }
    }
}
