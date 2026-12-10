import SwiftUI

/// Un círculo por tiempo y puntos pequeños para la subdivisión (igual que `BeatIndicator`
/// del original). El tiempo actual se dibuja grande y en color; los demás, pequeños y grises.
struct BeatIndicatorView: View {
    let beats: Int
    let subdivision: Int
    let accentFirst: Bool
    let currentBeat: Int
    let currentSub: Int

    var body: some View {
        Canvas { context, size in
            let count = max(1, beats)
            let slot = size.width / CGFloat(count)
            let diameter = min(30, slot * 0.6)

            for i in 0..<count {
                let cx = slot * CGFloat(i) + slot / 2
                let cy: CGFloat = 24
                let isCurrent = i == currentBeat
                let onBeat = isCurrent && currentSub == 0

                let color: Color
                if isCurrent {
                    // Naranja solo si ese tiempo suena acentuado (mismo criterio que el motor).
                    color = (i == 0 && beats > 1 && accentFirst) ? Theme.accent : Theme.beat
                } else {
                    color = Theme.off
                }
                let d = onBeat ? diameter : isCurrent ? diameter * 0.75 : diameter * 0.6
                context.fill(Path(ellipseIn: CGRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d)),
                             with: .color(color))

                if subdivision > 1 && isCurrent {
                    let spacing = min(12, slot / CGFloat(subdivision + 1))
                    let startX = cx - spacing * CGFloat(subdivision - 1) / 2
                    for s in 0..<subdivision {
                        let x = startX + CGFloat(s) * spacing
                        context.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: 50 - 3.5, width: 7, height: 7)),
                                     with: .color(s <= currentSub ? Theme.beat : Theme.off))
                    }
                }
            }
        }
        .frame(height: 64)
        .accessibilityElement()
        .accessibilityLabel(Text("Indicador de tiempo"))
        .accessibilityValue(currentBeat >= 0
                            ? Text("Tiempo \(currentBeat + 1) de \(beats)")
                            : Text("Detenido"))
    }
}
