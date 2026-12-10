import SwiftUI

/// Botón redondo que repite la acción mientras se mantiene pulsado: una vez al pulsar,
/// otra a los 400 ms, después cada 80 ms y, tras 15 repeticiones, cada 30 ms.
struct RepeatButton: View {
    let systemImage: String
    let size: CGFloat
    var background: Color = Theme.card
    let accessibilityLabel: LocalizedStringKey
    let action: @MainActor () -> Void

    /// `@GestureState` vuelve a `false` solo si el gesto se cancela, así que la repetición
    /// nunca se queda enganchada.
    @GestureState private var isPressed = false
    @State private var repeatTask: Task<Void, Never>?

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(Theme.text)
            .frame(width: size, height: size)
            .background(background, in: Circle())
            .opacity(isPressed ? 0.6 : 1)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressed) { _, pressed, _ in pressed = true }
            )
            .onChange(of: isPressed) { _, pressed in
                if pressed { beginRepeating() } else { stopRepeating() }
            }
            .onDisappear(perform: stopRepeating)
            .accessibilityElement()
            .accessibilityLabel(Text(accessibilityLabel))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                Haptics.light()
                action()
            }
    }

    private func beginRepeating() {
        Haptics.light()
        action()
        repeatTask?.cancel()
        repeatTask = Task { @MainActor in
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            var repeats = 0
            while !Task.isCancelled {
                action()
                repeats += 1
                let interval = repeats > 15 ? 30 : 80
                guard (try? await Task.sleep(for: .milliseconds(interval))) != nil else { return }
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }
}
