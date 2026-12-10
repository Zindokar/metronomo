import SwiftUI

@main
struct NovaMetronomeApp: App {
    @State private var audio: AudioController
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.applyUIKitAppearance()
        let audio = AudioController()
        #if DEBUG
        // Solo para las capturas de la App Store: con el argumento «-capturaSonando 3,0» la app
        // arranca mostrando el estado «sonando» en el tiempo 4, subdivisión 1, sin reproducir audio.
        if let valor = UserDefaults.standard.string(forKey: "capturaSonando") {
            let partes = valor.split(separator: ",").compactMap { Int($0) }
            if partes.count == 2 {
                audio.showPlayingStateForScreenshot(beat: partes[0], sub: partes[1])
            }
        }
        #endif
        _audio = State(initialValue: audio)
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
