import Foundation
import SwiftUI
import Testing
import UIKit
@testable import NovaMetronome

/// Capturas de la pantalla principal en el iPhone más estrecho (SE, 375 pt) y en el más
/// grande (Pro Max, 440 pt), en los tres idiomas, para comprobar que nada se corta.
///
/// Solo se ejecuta si se define SNAPSHOT_DIR, por ejemplo:
///   TEST_RUNNER_SNAPSHOT_DIR=/tmp/capturas xcodebuild test …
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
struct LayoutSnapshotTests {
    struct Device: Sendable {
        let name: String
        let size: CGSize
        let safeArea: UIEdgeInsets
    }

    nonisolated static let devices = [
        Device(name: "iPhoneSE", size: CGSize(width: 375, height: 667),
               safeArea: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0)),
        Device(name: "iPhoneProMax", size: CGSize(width: 440, height: 956),
               safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)),
        // Ventanas altas para ver todo el contenido desplazable de una vez.
        Device(name: "iPhoneSE-completo", size: CGSize(width: 375, height: 1150),
               safeArea: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0)),
        Device(name: "iPhoneProMax-completo", size: CGSize(width: 440, height: 1250),
               safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)),
    ]

    @Test(arguments: devices, ["es", "en", "pt"])
    func snapshot(device: Device, language: String) throws {
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]!)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let root = ContentView()
            .environment(AudioController())
            .environment(\.locale, Locale(identifier: language))
            .preferredColorScheme(.dark)
        let host = UIHostingController(rootView: root)

        // La ventana tiene que pertenecer a la escena de la app anfitriona para que se dibuje.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: device.size)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        // La ventana hereda el margen seguro del simulador anfitrión: se corrige para que
        // quede el del dispositivo simulado.
        let inherited = window.safeAreaInsets
        host.additionalSafeAreaInsets = UIEdgeInsets(top: device.safeArea.top - inherited.top,
                                                     left: 0,
                                                     bottom: device.safeArea.bottom - inherited.bottom,
                                                     right: 0)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let data = try #require(image.pngData())
        try data.write(to: directory.appendingPathComponent("\(device.name)-\(language).png"))
        window.isHidden = true
    }
}
