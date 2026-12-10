import Foundation
import SwiftUI
import Testing
import UIKit
@testable import NovaMetronome

/// Capturas para la App Store: pantalla de 6,9" (1320 × 2868 px), en los tres idiomas.
///
/// Solo se ejecuta si se define STORE_SCREENSHOT_DIR, por ejemplo:
///   TEST_RUNNER_STORE_SCREENSHOT_DIR=/tmp/capturas xcodebuild test … \
///     -only-testing:NovaMetronomeTests/StoreScreenshotTests
/// El simulador tiene que ser de escala @3x (cualquier iPhone Pro o Pro Max).
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["STORE_SCREENSHOT_DIR"] != nil))
struct StoreScreenshotTests {
    struct Scene: Sendable {
        let name: String
        let bpm: Int
        let beats: Int
        let subIndex: Int
        /// Tiempo y subdivisión que se muestran sonando; nil = parado.
        let playing: (beat: Int, sub: Int)?
    }

    nonisolated static let scenes = [
        Scene(name: "1-sonando", bpm: 96, beats: 4, subIndex: 2, playing: (beat: 0, sub: 1)),
        Scene(name: "2-siete-tiempos", bpm: 172, beats: 7, subIndex: 1, playing: (beat: 3, sub: 0)),
        Scene(name: "3-parado", bpm: 120, beats: 4, subIndex: 0, playing: nil),
    ]

    @Test(arguments: scenes, ["es", "en", "pt"])
    func screenshot(scene: Scene, language: String) throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["STORE_SCREENSHOT_DIR"]!)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // Ajustes que lee @AppStorage al aparecer la pantalla.
        let defaults = UserDefaults.standard
        defaults.set(scene.bpm, forKey: "bpm")
        defaults.set(scene.beats, forKey: "beats")
        defaults.set(scene.subIndex, forKey: "subIndex")
        defaults.set(80, forKey: "vol")
        defaults.set(85, forKey: "subVol")
        defaults.set(true, forKey: "accent")

        let audio = AudioController()
        if let playing = scene.playing {
            audio.showPlayingStateForScreenshot(beat: playing.beat, sub: playing.sub)
        }
        let root = ContentView()
            .environment(audio)
            .environment(\.locale, Locale(identifier: language))
            .preferredColorScheme(.dark)
        let host = UIHostingController(rootView: root)

        let windowScene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: windowScene)
        window.frame = CGRect(x: 0, y: 0, width: 440, height: 956)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        // Margen seguro de un iPhone de 6,9" (isla dinámica arriba, indicador de inicio abajo).
        let inherited = window.safeAreaInsets
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 62 - inherited.top, left: 0,
                                                     bottom: 34 - inherited.bottom, right: 0)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true // la App Store no admite transparencia
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let data = try #require(image.pngData())
        try data.write(to: directory.appendingPathComponent("\(language)-\(scene.name).png"))
        window.isHidden = true
    }
}
