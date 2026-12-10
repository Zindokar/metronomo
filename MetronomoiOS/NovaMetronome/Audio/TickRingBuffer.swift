import Synchronization

/// Un tick tal y como lo genera el motor: en qué muestra empieza y qué tiempo/subdivisión es.
struct TickEvent: Sendable, Equatable {
    /// Posición absoluta en muestras, en la misma línea de tiempo que `AudioTimeStamp.mSampleTime`.
    var sampleTime: Int64
    var beat: Int32
    var sub: Int32
}

/// Búfer circular de un productor (hilo de audio) y un consumidor (hilo principal), sin locks.
///
/// La memoria se reserva una sola vez en `init`, así que `push` es apto para tiempo real:
/// no asigna memoria, no bloquea y no llama a Objective-C. Los índices crecen sin límite y
/// se enmascaran al acceder; el productor publica con `.releasing` y el consumidor lee con
/// `.acquiring`, de modo que el contenido de la ranura es visible antes que el índice.
final class TickRingBuffer: @unchecked Sendable {
    // Propiedades de instancia (no `static`) para que el hilo de audio no pase nunca por
    // la inicialización perezosa de globales (`swift_once`).
    let capacity: Int
    private let mask: Int
    private let slots: UnsafeMutablePointer<TickEvent>
    private let writeIndex = Atomic<Int>(0)
    private let readIndex = Atomic<Int>(0)

    /// - Parameter capacity: se redondea a la siguiente potencia de dos.
    init(capacity: Int = 256) {
        var size = 1
        while size < capacity { size <<= 1 }
        self.capacity = size
        mask = size - 1
        slots = .allocate(capacity: size)
        slots.initialize(repeating: TickEvent(sampleTime: 0, beat: 0, sub: 0), count: size)
    }

    deinit {
        slots.deinitialize(count: capacity)
        slots.deallocate()
    }

    // MARK: Productor (hilo de audio)

    /// Añade un evento. Si el búfer está lleno lo descarta y devuelve `false`.
    @discardableResult
    @inline(__always)
    func push(_ event: TickEvent) -> Bool {
        let w = writeIndex.load(ordering: .relaxed)
        let r = readIndex.load(ordering: .acquiring)
        guard w &- r < capacity else { return false }
        slots[w & mask] = event
        writeIndex.store(w &+ 1, ordering: .releasing)
        return true
    }

    // MARK: Consumidor (hilo principal)

    /// Saca el evento más antiguo, si lo hay.
    func pop() -> TickEvent? {
        let r = readIndex.load(ordering: .relaxed)
        let w = writeIndex.load(ordering: .acquiring)
        guard r != w else { return nil }
        let event = slots[r & mask]
        readIndex.store(r &+ 1, ordering: .releasing)
        return event
    }

    /// Saca todos los eventos que ya han empezado a sonar (`sampleTime <= limit`)
    /// y devuelve el último de ellos.
    func popLatest(upTo limit: Int64) -> TickEvent? {
        var r = readIndex.load(ordering: .relaxed)
        let w = writeIndex.load(ordering: .acquiring)
        var latest: TickEvent?
        while r != w {
            let event = slots[r & mask]
            if event.sampleTime > limit { break }
            latest = event
            r &+= 1
        }
        readIndex.store(r, ordering: .releasing)
        return latest
    }

    /// Descarta todo lo pendiente. Lo llama el consumidor.
    func clear() {
        readIndex.store(writeIndex.load(ordering: .acquiring), ordering: .releasing)
    }
}
