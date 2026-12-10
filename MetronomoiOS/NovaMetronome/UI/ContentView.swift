import SwiftUI

/// Las ocho subdivisiones de la rejilla 4×2.
struct SubdivisionOption: Identifiable, Sendable {
    let value: Int
    let name: LocalizedStringResource
    var id: Int { value }

    static let all: [SubdivisionOption] = [
        .init(value: 1, name: "Negras"),
        .init(value: 2, name: "Corcheas"),
        .init(value: 3, name: "Tresillos"),
        .init(value: 4, name: "Semicorch."),
        .init(value: 5, name: "Quintillos"),
        .init(value: 6, name: "Seisillos"),
        .init(value: 7, name: "Septillos"),
        .init(value: 8, name: "Fusas"),
    ]
}

/// Pantalla principal (equivale a `MainPage.cs`): ajustes desplazables arriba e indicador
/// y botón Iniciar/Detener fijos abajo, al alcance del pulgar.
struct ContentView: View {
    @Environment(AudioController.self) private var audio

    // Mismas claves que las preferencias de la versión MAUI.
    @AppStorage("bpm") private var bpm = 120
    @AppStorage("beats") private var beats = 4
    @AppStorage("subIndex") private var subIndex = 0
    @AppStorage("vol") private var volume = 80
    @AppStorage("subVol") private var subVolume = 85
    @AppStorage("accent") private var accentFirst = true

    @State private var bpmText = "120"
    @State private var bpmSelection: TextSelection?
    @FocusState private var bpmFocused: Bool

    private var subdivision: Int { SubdivisionOption.all[subIndex.clamped(to: 0...7)].value }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    tempoSection
                    beatsCard
                    subdivisionCard
                    volumeCard
                    accentCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .contentShape(Rectangle())
                .onTapGesture { bpmFocused = false } // tocar fuera confirma el BPM
            }
            .scrollDismissesKeyboard(.immediately)
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Aceptar") { bpmFocused = false }
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(Theme.beat)
        .onAppear(perform: applyStoredSettings)
        .onChange(of: bpm) { _, value in audio.engine.bpm = value }
        .onChange(of: beats) { _, value in audio.engine.beatsPerBar = value }
        .onChange(of: subIndex) { _, _ in audio.engine.subdivision = subdivision }
        .onChange(of: volume) { _, value in audio.engine.masterVolume = Float(value) / 100 }
        .onChange(of: subVolume) { _, value in audio.engine.subVolume = Float(value) / 100 }
        .onChange(of: accentFirst) { _, value in audio.engine.accentFirst = value }
        .alert("No se pudo iniciar el audio", isPresented: Binding(
            get: { audio.startError != nil },
            set: { if !$0 { audio.startError = nil } }
        )) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(verbatim: audio.startError ?? "")
        }
    }

    // MARK: Tempo

    private var tempoSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                RepeatButton(systemImage: "minus", size: 64, accessibilityLabel: "Bajar el tempo") {
                    setBpm(bpm - 1)
                }
                bpmField
                RepeatButton(systemImage: "plus", size: 64, accessibilityLabel: "Subir el tempo") {
                    setBpm(bpm + 1)
                }
            }
            .padding(.top, 8)

            Text("BPM · toca el número para escribirlo")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)

            Slider(value: Binding(get: { Double(bpm) },
                                  set: { setBpm(Int($0.rounded())) }),
                   in: Double(MetronomeEngine.bpmRange.lowerBound)...Double(MetronomeEngine.bpmRange.upperBound),
                   step: 1)
                .frame(height: 48)
                .accessibilityLabel(Text("Tempo en BPM"))
        }
    }

    private var bpmField: some View {
        TextField("", text: $bpmText, selection: $bpmSelection)
            .font(.system(size: 76, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .keyboardType(.numberPad)
            .focused($bpmFocused)
            .tint(Theme.accent)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text("Tempo en BPM"))
            .onChange(of: bpmText) { _, text in
                // Solo dígitos y como mucho 3 cifras.
                let digits = String(text.filter { ("0"..."9").contains($0) }.prefix(3))
                if digits != text { bpmText = digits }
            }
            .onChange(of: bpmFocused) { _, focused in
                if focused {
                    // Seleccionar todo al empezar a escribir, como en el original.
                    Task { @MainActor in
                        bpmSelection = TextSelection(range: bpmText.startIndex..<bpmText.endIndex)
                    }
                } else {
                    commitBpmText()
                }
            }
            .onSubmit(commitBpmText)
    }

    private func setBpm(_ value: Int) {
        let clamped = value.clamped(to: MetronomeEngine.bpmRange)
        bpm = clamped
        audio.engine.bpm = clamped
        bpmText = String(clamped)
    }

    private func commitBpmText() {
        if let value = Int(bpmText) { setBpm(value) } else { bpmText = String(bpm) }
    }

    // MARK: Tiempos por compás

    private var beatsCard: some View {
        HStack(spacing: 8) {
            Text("Tiempos por compás")
                .font(.system(size: 14))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            RepeatButton(systemImage: "minus", size: 52, background: Theme.control,
                         accessibilityLabel: "Quitar un tiempo") {
                beats = (beats - 1).clamped(to: MetronomeEngine.beatsRange)
            }
            Text(verbatim: String(beats))
                .font(.system(size: 30, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .frame(width: 64)
                .accessibilityLabel(Text("Tiempos por compás"))
            RepeatButton(systemImage: "plus", size: 52, background: Theme.control,
                         accessibilityLabel: "Añadir un tiempo") {
                beats = (beats + 1).clamped(to: MetronomeEngine.beatsRange)
            }
        }
        .card()
    }

    // MARK: Subdivisión

    private var subdivisionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Subdivisión")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Array(SubdivisionOption.all.enumerated()), id: \.element.id) { index, option in
                    subdivisionButton(option, selected: index == subIndex) {
                        Haptics.light()
                        subIndex = index
                    }
                }
            }
        }
        .card()
    }

    private func subdivisionButton(_ option: SubdivisionOption, selected: Bool,
                                   action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(verbatim: String(option.value))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(selected ? Theme.background : Theme.text)
                Text(option.name)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? Theme.background : Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(selected ? Theme.beat : Theme.card,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Volúmenes

    private var volumeCard: some View {
        VStack(spacing: 2) {
            labelWithValue("Volumen", value: volume)
            Slider(value: percentBinding($volume), in: 0...100, step: 1)
                .frame(height: 44)
                .accessibilityLabel(Text("Volumen"))
            labelWithValue("Volumen subdivisión", value: subVolume)
            Slider(value: percentBinding($subVolume), in: 0...100, step: 1)
                .frame(height: 44)
                .accessibilityLabel(Text("Volumen subdivisión"))
        }
        .card()
    }

    private func labelWithValue(_ title: LocalizedStringKey, value: Int) -> some View {
        HStack {
            sectionLabel(title)
            Spacer()
            Text((Double(value) / 100).formatted(.percent.precision(.fractionLength(0))))
                .font(.system(size: 14))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
        }
    }

    private func percentBinding(_ value: Binding<Int>) -> Binding<Double> {
        Binding(get: { Double(value.wrappedValue) },
                set: { value.wrappedValue = Int($0.rounded()).clamped(to: 0...100) })
    }

    // MARK: Acento

    private var accentCard: some View {
        Toggle(isOn: $accentFirst) {
            Text("Acentuar el primer tiempo")
                .font(.system(size: 16))
                .foregroundStyle(Theme.text)
        }
        .tint(Theme.accent)
        .frame(minHeight: 48)
        .card()
    }

    // MARK: Indicador + Iniciar/Detener

    private var bottomBar: some View {
        VStack(spacing: 12) {
            BeatIndicatorView(beats: beats, subdivision: subdivision, accentFirst: accentFirst,
                              currentBeat: audio.currentBeat, currentSub: audio.currentSub)
                .card(padding: 4)

            Button {
                Haptics.light()
                bpmFocused = false
                audio.toggle()
            } label: {
                // LocalizedStringKey explícito: un ternario de literales daría un String
                // y el texto no se traduciría.
                Label(audio.isPlaying ? LocalizedStringKey("Detener") : LocalizedStringKey("Iniciar"),
                      systemImage: audio.isPlaying ? "stop.fill" : "play.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background(audio.isPlaying ? Theme.stop : Theme.play,
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Theme.background)
    }

    // MARK: Utilidades

    private func sectionLabel(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(Theme.secondaryText)
    }

    /// Pasa al motor los ajustes guardados (corrigiendo valores fuera de rango).
    private func applyStoredSettings() {
        bpm = bpm.clamped(to: MetronomeEngine.bpmRange)
        beats = beats.clamped(to: MetronomeEngine.beatsRange)
        subIndex = subIndex.clamped(to: 0...(SubdivisionOption.all.count - 1))
        volume = volume.clamped(to: 0...100)
        subVolume = subVolume.clamped(to: 0...100)

        let engine = audio.engine
        engine.bpm = bpm
        engine.beatsPerBar = beats
        engine.subdivision = subdivision
        engine.masterVolume = Float(volume) / 100
        engine.subVolume = Float(subVolume) / 100
        engine.accentFirst = accentFirst
        bpmText = String(bpm)
    }
}

/// Atenúa el botón mientras se pulsa.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

#Preview {
    ContentView()
        .environment(AudioController())
        .preferredColorScheme(.dark)
}
