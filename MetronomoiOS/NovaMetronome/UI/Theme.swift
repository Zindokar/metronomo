import SwiftUI
import UIKit

/// Colores del tema oscuro (los mismos que `MainPage.cs`).
enum Theme {
    static let background = Color(hex: 0x1C1E24)
    static let card = Color(hex: 0x282B33)
    static let control = Color(hex: 0x353946)
    static let text = Color(hex: 0xE6E8EE)
    static let secondaryText = Color(hex: 0x969BA8)
    static let accent = Color(hex: 0xFF8C42)
    static let beat = Color(hex: 0x5AAAFF)
    static let play = Color(hex: 0x2E7D50)
    static let stop = Color(hex: 0xA03C3C)
    /// Círculos apagados del indicador.
    static let off = Color(hex: 0x464A56)

    /// Ajustes de UIKit que SwiftUI no expone (pista derecha y pulgar del deslizador,
    /// pulgar del interruptor).
    @MainActor
    static func applyUIKitAppearance() {
        UISlider.appearance().maximumTrackTintColor = UIColor(control)
        UISlider.appearance().thumbTintColor = UIColor(text)
        UISwitch.appearance().thumbTintColor = UIColor(text)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

/// Vibración ligera al tocar un botón.
@MainActor
enum Haptics {
    private static let generator = UIImpactFeedbackGenerator(style: .light)

    static func light() {
        generator.impactOccurred()
    }
}

/// Tarjeta redondeada (equivale a `CardOf` del original).
struct CardModifier: ViewModifier {
    var padding = EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }
    func card(padding: CGFloat) -> some View {
        modifier(CardModifier(padding: EdgeInsets(top: padding, leading: padding, bottom: padding, trailing: padding)))
    }
}
