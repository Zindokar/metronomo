import AVFoundation
import Observation
import QuartzCore
import UIKit

/// Salida de audio y sincronización del indicador (equivale a `AudioPlayer.iOS.cs`).
///
/// - Sesión `.playback`: suena aunque el interruptor de silencio esté activado.
/// - `AVAudioEngine` + `AVAudioSourceNode` en float32 mono a la frecuencia nativa.
/// - Un `CADisplayLink` (solo mientras suena) calcula qué muestra está saliendo por el
///   altavoz y muestra el último tick que ya ha sonado, no el último calculado.
@MainActor
@Observable
final class AudioController {
    @ObservationIgnored let engine = MetronomeEngine()

    private(set) var isPlaying = false
    /// Tiempo y subdivisión que están sonando ahora mismo (-1 si está parado).
    private(set) var currentBeat = -1
    private(set) var currentSub = -1
    /// Mensaje de error si no se pudo arrancar el audio.
    var startError: String?

    @ObservationIgnored private var avEngine: AVAudioEngine?
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var latencyFrames = 0.0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let secondsPerHostTick: Double

    init() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        secondsPerHostTick = Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
        registerNotifications()
    }

    // MARK: Arranque y parada

    func toggle() {
        if isPlaying { stop() } else { start() }
    }

    func start() {
        guard !isPlaying else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try? session.setPreferredIOBufferDuration(0.005) // ~5 ms; es solo una preferencia
            try session.setActive(true)

            let sampleRate = session.sampleRate > 0 ? session.sampleRate : 48_000
            engine.setSampleRate(sampleRate)
            engine.reset() // siempre se empieza en el tiempo 1
            latencyFrames = (session.outputLatency + session.ioBufferDuration) * sampleRate

            guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                             channels: 1, interleaved: false) else {
                throw CocoaError(.featureUnsupported)
            }
            let av = AVAudioEngine()
            let source = Self.makeSourceNode(format: format, engine: engine)
            av.attach(source)
            av.connect(source, to: av.mainMixerNode, format: format)
            av.prepare()
            try av.start()
            avEngine = av
        } catch {
            teardown()
            startError = error.localizedDescription
            return
        }

        isPlaying = true
        UIApplication.shared.isIdleTimerDisabled = true
        startDisplayLink()
    }

    func stop() {
        guard isPlaying || avEngine != nil else { return }
        teardown()
        isPlaying = false
        currentBeat = -1
        currentSub = -1
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func teardown() {
        displayLink?.invalidate()
        displayLink = nil
        avEngine?.stop()
        avEngine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Crea el nodo fuera del actor principal: un cierre creado en un contexto `@MainActor`
    /// heredaría ese aislamiento y Swift 6 comprobaría en tiempo de ejecución que se llama
    /// desde el hilo principal, lo que fallaría en el hilo de audio.
    nonisolated private static func makeSourceNode(format: AVAudioFormat, engine: MetronomeEngine) -> AVAudioSourceNode {
        // Sin retain/release en el hilo de audio: el controlador mantiene vivo el motor.
        unowned(unsafe) let motor = engine
        return AVAudioSourceNode(format: format) { isSilence, timestamp, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard buffers.count > 0, let first = buffers[0].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            let frames = Int(frameCount)
            let ts = timestamp.pointee
            let hostTime = ts.mFlags.contains(.hostTimeValid) ? ts.mHostTime : mach_absolute_time()
            motor.render(into: first, frameCount: frames, sampleTime: Int64(ts.mSampleTime), hostTime: hostTime)
            // El formato es mono, pero si el sistema pidiera más canales se copia el primero.
            if buffers.count > 1 {
                for channel in 1..<buffers.count {
                    buffers[channel].mData?.copyMemory(from: first, byteCount: frames * MemoryLayout<Float>.size)
                }
            }
            isSilence.pointee = false
            return noErr
        }
    }

    // MARK: Indicador sincronizado con lo que suena

    private func startDisplayLink() {
        let target = DisplayLinkTarget { [weak self] in self?.updateIndicator() }
        let link = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func updateIndicator() {
        let clock = engine.renderClock()
        guard clock.hostTime != 0 else { return }
        // Muestra que se está renderizando ahora (extrapolada desde el último render)
        // menos lo que aún está en el búfer y en la latencia de salida.
        let now = mach_absolute_time()
        let elapsed = now > clock.hostTime ? Double(now - clock.hostTime) * secondsPerHostTick : 0
        let playing = Double(clock.sampleTime) + elapsed * engine.sampleRate - latencyFrames
        guard let tick = engine.ticks.popLatest(upTo: Int64(playing.rounded(.down))) else { return }
        let beat = Int(tick.beat), sub = Int(tick.sub)
        if beat != currentBeat || sub != currentSub {
            currentBeat = beat
            currentSub = sub
        }
    }

    #if DEBUG
    /// Solo para las capturas de la App Store: muestra la interfaz como si estuviera
    /// sonando, sin arrancar el audio. No existe en la compilación Release.
    func showPlayingStateForScreenshot(beat: Int, sub: Int) {
        isPlaying = true
        currentBeat = beat
        currentSub = sub
    }
    #endif

    // MARK: Interrupciones y cambios de ruta

    private func registerNotifications() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        // Llamadas, Siri, alarmas...: el sistema detiene el audio; se para limpiamente.
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: session, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue, let self else { return }
            MainActor.assumeIsolated { self.stop() }
        })

        // Auriculares desconectados: parar en vez de seguir sonando por el altavoz.
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification,
                                            object: session, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue, let self else { return }
            MainActor.assumeIsolated { self.stop() }
        })

        // Cambio de configuración del hardware (p. ej. otra frecuencia de muestreo): el motor
        // se ha detenido solo, así que la interfaz también debe volver a "Iniciar".
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange,
                                            object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.stop() }
        })

        // El servidor de audio se ha reiniciado: el motor ya no sirve.
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                            object: session, queue: .main) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.stop() }
        })
    }
}

/// Destino Objective-C para el `CADisplayLink` (que retiene a su destino, no al controlador).
@MainActor
private final class DisplayLinkTarget: NSObject {
    private let onFrame: @MainActor () -> Void

    init(onFrame: @escaping @MainActor () -> Void) {
        self.onFrame = onFrame
    }

    @objc func step(_ link: CADisplayLink) {
        onFrame()
    }
}
