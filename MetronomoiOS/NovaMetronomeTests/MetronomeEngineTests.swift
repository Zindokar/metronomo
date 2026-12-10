import Testing
@testable import NovaMetronome

/// Pruebas del motor renderizando audio sin dispositivo: se llama a `render` directamente,
/// igual que lo hace el render block de `AVAudioSourceNode`, en bloques de 256 muestras.
struct MetronomeEngineTests {
    static let sampleRate = 48_000.0

    // MARK: Utilidades

    /// Detecta el inicio de cada clic en el audio. Entre clics hay silencio exacto (0.0) y la
    /// primera muestra de cada clic también es 0 (ataque lineal desde cero), así que un
    /// clic empieza una muestra antes del primer valor distinto de cero tras un silencio.
    struct OnsetDetector {
        var minSilence = 64
        private(set) var onsets: [Int] = []
        private var zeros: Int
        private var position = 0

        init(minSilence: Int = 64) {
            self.minSilence = minSilence
            zeros = minSilence // el principio cuenta como silencio
        }

        mutating func feed(_ samples: UnsafeBufferPointer<Float>) {
            for sample in samples {
                if sample == 0 {
                    zeros += 1
                } else {
                    if zeros >= minSilence { onsets.append(position - 1) }
                    zeros = 0
                }
                position += 1
            }
        }
    }

    struct Rendered {
        var onsets: [Int]
        var events: [TickEvent]
        /// Audio completo, solo si se pidió guardarlo.
        var audio: [Float]
    }

    /// Renderiza `sampleCount` muestras en bloques, recogiendo inicios de clic y eventos.
    /// `startSample` es la posición absoluta de la primera muestra, para continuar un render.
    static func render(_ engine: MetronomeEngine, sampleCount: Int, block: Int = 256,
                       keepAudio: Bool = false, startSample: Int = 0) -> Rendered {
        var detector = OnsetDetector()
        var events: [TickEvent] = []
        var audio: [Float] = []
        if keepAudio { audio.reserveCapacity(sampleCount) }
        var buffer = [Float](repeating: 0, count: block)
        var position = 0
        while position < sampleCount {
            let n = min(block, sampleCount - position)
            buffer.withUnsafeMutableBufferPointer { ptr in
                engine.render(into: ptr.baseAddress!, frameCount: n, sampleTime: Int64(startSample + position))
                let chunk = UnsafeBufferPointer(rebasing: ptr[0..<n])
                detector.feed(chunk)
                if keepAudio { audio.append(contentsOf: chunk) }
            }
            while let event = engine.ticks.pop() { events.append(event) }
            position += n
        }
        return Rendered(onsets: detector.onsets, events: events, audio: audio)
    }

    static func makeEngine(bpm: Int, subdivision: Int, beats: Int = 4) -> MetronomeEngine {
        let engine = MetronomeEngine(sampleRate: sampleRate)
        engine.bpm = bpm
        engine.subdivision = subdivision
        engine.beatsPerBar = beats
        engine.reset()
        return engine
    }

    // MARK: Pruebas pedidas

    @Test("Número exacto de clics en 2 s a 120 BPM", arguments: [(1, 4), (3, 12), (4, 16), (8, 32)])
    func clickCountAt120(subdivision: Int, expected: Int) {
        let engine = Self.makeEngine(bpm: 120, subdivision: subdivision)
        let result = Self.render(engine, sampleCount: Int(2 * Self.sampleRate))

        #expect(result.onsets.count == expected)
        #expect(result.events.count == expected)

        // Y cada clic exactamente donde toca.
        let interval = Self.sampleRate * 60 / Double(120 * subdivision)
        for (k, onset) in result.onsets.enumerated() {
            #expect(Double(onset) == (Double(k) * interval).rounded(.up))
        }
    }

    @Test("El intervalo entre clics no deriva tras 10 minutos a 97 BPM")
    func noDriftAfterTenMinutes() {
        let engine = Self.makeEngine(bpm: 97, subdivision: 1)
        let sampleCount = Int(10 * 60 * Self.sampleRate)
        let result = Self.render(engine, sampleCount: sampleCount, block: 512)

        let interval = Self.sampleRate * 60 / 97 // 29 690,72… muestras, no es entero
        #expect(result.onsets.count == 970)       // 97 × 10 tiempos exactos
        #expect(result.events.count == 970)

        var maxError = 0.0
        for (k, onset) in result.onsets.enumerated() {
            maxError = max(maxError, abs(Double(onset) - Double(k) * interval))
        }
        for (k, event) in result.events.enumerated() {
            maxError = max(maxError, abs(Double(event.sampleTime) - Double(k) * interval))
        }
        #expect(maxError < 1, "Error máximo: \(maxError) muestras")

        // El último clic sigue cayendo en su sitio (sin deriva acumulada).
        let last = try! #require(result.onsets.last)
        #expect(abs(Double(last) - 969 * interval) < 1)
    }

    @Test("El pico de la subdivisión es el mismo a 40 y a 240 BPM")
    func subdivisionPeakIndependentOfTempo() {
        func subdivisionPeaks(bpm: Int) -> [Float] {
            let engine = Self.makeEngine(bpm: bpm, subdivision: 8)
            let result = Self.render(engine, sampleCount: Int(2 * Self.sampleRate), keepAudio: true)
            let audio = result.audio
            var peaks: [Float] = []
            for (i, event) in result.events.enumerated() where event.sub != 0 {
                let start = Int(event.sampleTime)
                let end = i + 1 < result.events.count ? Int(result.events[i + 1].sampleTime) : audio.count
                peaks.append(audio[start..<end].map(abs).max() ?? 0)
            }
            return peaks
        }

        let slow = subdivisionPeaks(bpm: 40)  // 9000 muestras entre clics
        let fast = subdivisionPeaks(bpm: 240) // 1500 muestras: el clic de 50 ms se corta
        #expect(!slow.isEmpty && !fast.isEmpty)
        let reference = try! #require(slow.first)
        #expect(reference > 0)
        #expect(slow.allSatisfy { $0 == reference })
        #expect(fast.allSatisfy { $0 == reference })
    }

    // MARK: Comportamiento heredado del original

    @Test("Al empezar se suena siempre el tiempo 1, acentuado")
    func startsOnBeatOne() {
        let engine = Self.makeEngine(bpm: 120, subdivision: 2)
        _ = Self.render(engine, sampleCount: 30_000) // a mitad de compás
        engine.reset()
        let result = Self.render(engine, sampleCount: 1_000, keepAudio: true)
        #expect(result.events.first == TickEvent(sampleTime: 0, beat: 0, sub: 0))

        // El clic acentuado (1760 Hz, amplitud 1.0) es más fuerte que el normal (0.9).
        let accentPeak = result.audio.map(abs).max() ?? 0
        engine.accentFirst = false
        engine.reset()
        let plain = Self.render(engine, sampleCount: 1_000, keepAudio: true)
        let beatPeak = plain.audio.map(abs).max() ?? 0
        #expect(accentPeak > beatPeak)
    }

    @Test("Un cambio de tempo se aplica en el siguiente tick sin cortar el clic que suena")
    func tempoChangeAppliesOnNextTick() {
        let engine = Self.makeEngine(bpm: 60, subdivision: 1)
        var head = Self.render(engine, sampleCount: 100, keepAudio: true)
        engine.bpm = 120
        let tail = Self.render(engine, sampleCount: 100_000, keepAudio: true, startSample: 100)
        head.audio.append(contentsOf: tail.audio)

        // El primer clic (50 ms = 2400 muestras) suena entero.
        #expect(head.audio[1..<2400].allSatisfy { $0 != 0 })
        // El siguiente tick ya estaba programado a 60 BPM; a partir de ahí, 120 BPM.
        let times = (head.events + tail.events).map(\.sampleTime)
        #expect(Array(times.prefix(4)) == [0, 48_000, 72_000, 96_000])
    }

    @Test("Reducir los tiempos a mitad de compás ajusta el índice como el original")
    func reducingBeatsWrapsIndex() {
        let engine = Self.makeEngine(bpm: 120, subdivision: 1, beats: 8)
        // Ticks 0…6 (tiempos 1 a 7): el siguiente sería el tiempo 8 (índice 7).
        let first = Self.render(engine, sampleCount: 6 * 24_000 + 1)
        #expect(first.events.map(\.beat) == [0, 1, 2, 3, 4, 5, 6])
        engine.beatsPerBar = 4
        let second = Self.render(engine, sampleCount: 2 * 24_000)
        #expect(second.events.map(\.beat) == [0, 1])
    }

    @Test("Reducir la subdivisión a mitad de tiempo pasa al siguiente tiempo")
    func reducingSubdivisionWrapsIndex() {
        let engine = Self.makeEngine(bpm: 60, subdivision: 4)
        // Ticks del tiempo 1: sub 0, 1, 2 (el siguiente sería la sub 3).
        let first = Self.render(engine, sampleCount: 2 * 12_000 + 1)
        #expect(first.events.map(\.sub) == [0, 1, 2])
        engine.subdivision = 2
        let second = Self.render(engine, sampleCount: 12_000 + 1)
        #expect(second.events.first.map { [$0.beat, $0.sub] } == [1, 0])
    }

    @Test("Con el volumen de subdivisión a 0 solo suenan los tiempos")
    func silentSubdivisions() {
        let engine = Self.makeEngine(bpm: 120, subdivision: 4)
        engine.subVolume = 0
        let result = Self.render(engine, sampleCount: Int(2 * Self.sampleRate))
        #expect(result.events.count == 16) // los ticks se siguen generando…
        #expect(result.onsets.count == 4)  // …pero solo suenan los tiempos
    }

    @Test("Los parámetros se limitan a sus rangos")
    func parameterRanges() {
        let engine = MetronomeEngine()
        engine.bpm = 5; #expect(engine.bpm == 20)
        engine.bpm = 999; #expect(engine.bpm == 400)
        engine.beatsPerBar = 0; #expect(engine.beatsPerBar == 1)
        engine.beatsPerBar = 40; #expect(engine.beatsPerBar == 16)
        engine.subdivision = 0; #expect(engine.subdivision == 1)
        engine.subdivision = 9; #expect(engine.subdivision == 8)
        engine.masterVolume = 2; #expect(engine.masterVolume == 1)
        engine.subVolume = -1; #expect(engine.subVolume == 0)
    }

    @Test("El búfer circular descarta cuando está lleno y conserva el orden")
    func ringBuffer() {
        let ring = TickRingBuffer(capacity: 4)
        for i in 0..<6 { ring.push(TickEvent(sampleTime: Int64(i), beat: 0, sub: 0)) }
        #expect(ring.pop()?.sampleTime == 0)
        #expect(ring.popLatest(upTo: 2)?.sampleTime == 2)
        #expect(ring.pop()?.sampleTime == 3)
        #expect(ring.pop() == nil)
    }
}
