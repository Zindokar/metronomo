import Foundation
import Synchronization

/// Motor del metrónomo: traducción directa de `MetronomoMovil/Core/MetronomeEngine.cs`.
///
/// Los clics se generan dentro de `render` contando muestras, así que el tempo es exacto a
/// nivel de muestra y no depende de temporizadores ni del hilo de la interfaz.
/// No usa AVFoundation: se puede probar renderizando audio sin dispositivo.
///
/// Reparto de hilos:
/// - Los parámetros (tempo, compás, subdivisión, acento, volúmenes) son `Atomic`: la
///   interfaz los escribe y el render los lee.
/// - El estado del render vive en memoria reservada a mano y solo lo toca el hilo de audio.
/// - Los clics precalculados solo se sustituyen en `setSampleRate`, con el audio parado.
/// - Los ticks salen hacia la interfaz por `ticks`, un búfer circular sin locks.
final class MetronomeEngine: @unchecked Sendable {
    static let bpmRange = 20...400
    static let beatsRange = 1...16
    static let subdivisionRange = 1...8

    // MARK: Parámetros (escritos por la interfaz, leídos por el hilo de audio)

    private let bpmValue = Atomic<Int>(120)
    private let beatsValue = Atomic<Int>(4)
    private let subdivisionValue = Atomic<Int>(1)
    private let accentValue = Atomic<Bool>(true)
    private let masterBits = Atomic<UInt32>(Float(0.8).bitPattern)
    private let subVolumeBits = Atomic<UInt32>(Float(0.85).bitPattern)

    var bpm: Int {
        get { bpmValue.load(ordering: .relaxed) }
        set { bpmValue.store(newValue.clamped(to: Self.bpmRange), ordering: .relaxed) }
    }

    var beatsPerBar: Int {
        get { beatsValue.load(ordering: .relaxed) }
        set { beatsValue.store(newValue.clamped(to: Self.beatsRange), ordering: .relaxed) }
    }

    var subdivision: Int {
        get { subdivisionValue.load(ordering: .relaxed) }
        set { subdivisionValue.store(newValue.clamped(to: Self.subdivisionRange), ordering: .relaxed) }
    }

    var accentFirst: Bool {
        get { accentValue.load(ordering: .relaxed) }
        set { accentValue.store(newValue, ordering: .relaxed) }
    }

    /// Volumen general, de 0 a 1.
    var masterVolume: Float {
        get { Float(bitPattern: masterBits.load(ordering: .relaxed)) }
        set { masterBits.store(newValue.clamped(to: 0...1).bitPattern, ordering: .relaxed) }
    }

    /// Volumen de las subdivisiones, de 0 a 1.
    var subVolume: Float {
        get { Float(bitPattern: subVolumeBits.load(ordering: .relaxed)) }
        set { subVolumeBits.store(newValue.clamped(to: 0...1).bitPattern, ordering: .relaxed) }
    }

    // MARK: Comunicación con la interfaz

    /// Ticks generados, para que la interfaz los muestre cuando realmente suenen.
    let ticks = TickRingBuffer(capacity: 256)

    /// Último instante de render: (`mSampleTime` del principio del búfer, `mHostTime`).
    /// Va en un único atómico de doble palabra para que nunca se lea un par a medias.
    private let clock = Atomic<WordPair>(WordPair(first: 0, second: 0))

    // MARK: Estado del hilo de audio

    /// Clics precalculados para la frecuencia de muestreo actual.
    private struct ClickBank {
        var sampleRate: Double
        var accent: UnsafeMutableBufferPointer<Float>
        var beat: UnsafeMutableBufferPointer<Float>
        var sub: UnsafeMutableBufferPointer<Float>

        init(sampleRate: Double) {
            self.sampleRate = sampleRate
            accent = MetronomeEngine.makeClick(frequency: 1760, amplitude: 1.0, sampleRate: sampleRate)
            beat = MetronomeEngine.makeClick(frequency: 1320, amplitude: 0.9, sampleRate: sampleRate)
            sub = MetronomeEngine.makeClick(frequency: 2400, amplitude: 0.85, sampleRate: sampleRate)
        }

        func free() {
            accent.deallocate()
            beat.deallocate()
            sub.deallocate()
        }
    }

    private struct RenderState {
        var samplesToNextTick: Double = 0
        var beatIndex = 0
        var subIndex = 0
        var current: UnsafePointer<Float>?
        var currentLength = 0
        var currentPos = 0
        var currentGain: Float = 1
    }

    // Punteros `let`: acceder a ellos no pasa por las comprobaciones dinámicas de
    // exclusividad que Swift aplica a las propiedades `var` de una clase.
    private let bank: UnsafeMutablePointer<ClickBank>
    private let state: UnsafeMutablePointer<RenderState>

    init(sampleRate: Double = 48_000) {
        bank = .allocate(capacity: 1)
        bank.initialize(to: ClickBank(sampleRate: sampleRate))
        state = .allocate(capacity: 1)
        state.initialize(to: RenderState())
    }

    deinit {
        bank.pointee.free()
        bank.deinitialize(count: 1)
        bank.deallocate()
        state.deinitialize(count: 1)
        state.deallocate()
    }

    var sampleRate: Double { bank.pointee.sampleRate }

    /// Ajusta la frecuencia de muestreo a la nativa del dispositivo y recalcula los clics.
    /// Llamar solo con el audio parado.
    func setSampleRate(_ sampleRate: Double) {
        guard sampleRate > 0, sampleRate != bank.pointee.sampleRate else { return }
        let old = bank.pointee
        bank.pointee = ClickBank(sampleRate: sampleRate)
        state.pointee.current = nil // apuntaba a los clics que se van a liberar
        old.free()
    }

    /// Vuelve al primer tiempo del compás. Llamar con el audio parado, antes de empezar.
    func reset() {
        state.pointee = RenderState()
        ticks.clear()
        clock.store(WordPair(first: 0, second: 0), ordering: .releasing)
    }

    /// Último instante de render publicado. `hostTime == 0` si todavía no ha sonado nada.
    func renderClock() -> (sampleTime: Int64, hostTime: UInt64) {
        let pair = clock.load(ordering: .acquiring)
        return (Int64(Int(bitPattern: pair.first)), UInt64(pair.second))
    }

    // MARK: Render (tiempo real)

    /// Rellena `frameCount` muestras mono en `out`.
    ///
    /// Apto para tiempo real: no asigna memoria, no usa locks, no llama a Objective-C.
    /// - Parameters:
    ///   - sampleTime: posición de la primera muestra del búfer (la de `AudioTimeStamp`).
    ///   - hostTime: `mHostTime` del render, para que la interfaz extrapole la posición.
    func render(into out: UnsafeMutablePointer<Float>, frameCount: Int, sampleTime: Int64, hostTime: UInt64 = 0) {
        clock.store(WordPair(first: UInt(bitPattern: Int(sampleTime)), second: UInt(hostTime)), ordering: .releasing)

        let clicks = bank.pointee
        var s = state.pointee
        let master = masterVolume

        var i = 0
        while i < frameCount {
            if s.samplesToNextTick <= 0 {
                triggerTick(&s, clicks: clicks, at: sampleTime &+ Int64(i))
                let bpm = bpmValue.load(ordering: .relaxed)
                let subdivision = subdivisionValue.load(ordering: .relaxed)
                s.samplesToNextTick += clicks.sampleRate * 60.0 / (Double(bpm) * Double(subdivision))
            }

            var sample: Float = 0
            if let click = s.current {
                sample = click[s.currentPos] * s.currentGain * master
                s.currentPos += 1
                if s.currentPos >= s.currentLength { s.current = nil }
            }
            out[i] = sample

            s.samplesToNextTick -= 1.0
            i += 1
        }

        state.pointee = s
    }

    /// Igual que `TriggerTick` del original, incluido el ajuste de índices cuando se
    /// reducen los tiempos o la subdivisión a mitad de compás.
    @inline(__always)
    private func triggerTick(_ s: inout RenderState, clicks: ClickBank, at position: Int64) {
        let beats = beatsValue.load(ordering: .relaxed)
        let subdivision = subdivisionValue.load(ordering: .relaxed)
        if s.beatIndex >= beats { s.beatIndex = 0 }
        if s.subIndex >= subdivision {
            s.subIndex = 0
            s.beatIndex = (s.beatIndex + 1) % beats
        }

        if s.subIndex == 0 {
            let accent = accentValue.load(ordering: .relaxed) && s.beatIndex == 0 && beats > 1
            let click = accent ? clicks.accent : clicks.beat
            s.current = UnsafePointer(click.baseAddress)
            s.currentLength = click.count
            s.currentGain = 1
        } else {
            s.current = UnsafePointer(clicks.sub.baseAddress)
            s.currentLength = clicks.sub.count
            s.currentGain = subVolume
            if s.currentGain <= 0 { s.current = nil }
        }
        s.currentPos = 0

        ticks.push(TickEvent(sampleTime: position, beat: Int32(s.beatIndex), sub: Int32(s.subIndex)))

        s.subIndex += 1
        if s.subIndex >= subdivision {
            s.subIndex = 0
            s.beatIndex = (s.beatIndex + 1) % beats
        }
    }

    // MARK: Síntesis de los clics

    /// Senoide de 50 ms con ataque lineal de 1 ms y decaimiento exp(-t / 0.012).
    private static func makeClick(frequency: Double, amplitude: Float, sampleRate: Double) -> UnsafeMutableBufferPointer<Float> {
        let length = Int(sampleRate * 0.05)                   // 50 ms
        let attack = max(1, Int(sampleRate * 0.001))         // 1 ms de ataque para evitar chasquidos
        let data = UnsafeMutableBufferPointer<Float>.allocate(capacity: length)
        for i in 0..<length {
            let t = Double(i) / sampleRate
            let envelope = exp(-t / 0.012) * min(1.0, Double(i) / Double(attack))
            data[i] = Float(Double(amplitude) * envelope * sin(2 * Double.pi * frequency * t))
        }
        return data
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
