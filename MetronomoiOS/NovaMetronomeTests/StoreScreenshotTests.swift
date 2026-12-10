import Foundation
import SwiftUI
import Testing
import UIKit
@testable import NovaMetronome

/// Capturas de iPhone para la App Store: 1206 × 2622 px (402 × 874 pt a @3x), en los tres idiomas.
/// Las del iPhone Duo (cerrado y abierto) se sacan del simulador del Duo: véase el README.
///
/// Solo se ejecuta si se define STORE_SCREENSHOT_DIR, por ejemplo:
///   TEST_RUNNER_STORE_SCREENSHOT_DIR=/tmp/capturas xcodebuild test … \
///     -only-testing:NovaMetronomeTests/StoreScreenshotTests
/// La imagen se dibuja siempre a @3x, sea cual sea el simulador.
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
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        // Margen seguro de un iPhone de 6,3" (isla dinámica arriba, indicador de inicio abajo).
        // El margen que hereda la ventana depende del simulador (en el iPhone Duo cerrado la
        // cámara deja uno a la derecha) y no es definitivo hasta después de maquetar, así que se
        // mide el margen real y se corrige hasta que coincide con el deseado.
        let desired = UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
        for _ in 0..<3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            let actual = host.view.safeAreaInsets
            let extra = host.additionalSafeAreaInsets
            host.additionalSafeAreaInsets = UIEdgeInsets(
                top: extra.top + desired.top - actual.top,
                left: extra.left + desired.left - actual.left,
                bottom: extra.bottom + desired.bottom - actual.bottom,
                right: extra.right + desired.right - actual.right)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        #expect(host.view.safeAreaInsets == desired)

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
