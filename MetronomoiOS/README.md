# Nova Metronome para iOS (nativo)

Port nativo del metrónomo para iPhone, escrito en Swift 6 y SwiftUI sin dependencias de
terceros. Tiene las mismas funciones, el mismo aspecto y el mismo sonido que la versión MAUI
(`MetronomoMovil/`), pero es más ligero y tiene menos latencia.

- iOS 18 o posterior (los mismos iPhone que iOS 17: XS/XR y posteriores), solo iPhone, en vertical.
- Disponible en español, inglés y portugués (según el idioma del sistema).
- Suena aunque el interruptor de silencio esté activado y la pantalla no se apaga mientras suena.

## Estructura

```
MetronomoiOS/
├── NovaMetronome.xcodeproj
├── Info.plist                  Claves que Xcode no genera (idiomas)
├── NovaMetronome/
│   ├── App/                    Punto de entrada
│   ├── Audio/
│   │   ├── MetronomeEngine.swift   Motor (traducción de Core/MetronomeEngine.cs)
│   │   ├── TickRingBuffer.swift    Búfer circular sin locks audio → interfaz
│   │   └── AudioController.swift   AVAudioSession, AVAudioEngine, interrupciones
│   ├── UI/                     Pantalla principal (equivale a MainPage.cs)
│   └── Resources/              Iconos, pantalla de inicio y traducciones
└── NovaMetronomeTests/         Pruebas del motor y capturas de la interfaz
```

### Cómo funciona el audio

- **Generación de los clics.** Se generan dentro del render block de `AVAudioSourceNode`
  contando muestras, en float32 mono a la frecuencia nativa de la sesión. El intervalo entre
  ticks se acumula en `Double`, así que el tempo es exacto a nivel de muestra y no deriva.
- **El render block es de tiempo real.** No reserva memoria, no usa locks, no llama a
  Objective-C y no tiene `print` ni `async`. Los clics se precalculan al cambiar la
  frecuencia de muestreo.
- **De la interfaz al motor.** La interfaz pasa los parámetros con atómicos (módulo
  `Synchronization`).
- **Del motor a la interfaz.** Los ticks llegan por un búfer circular de un productor y
  un consumidor.
- **Sincronización del indicador.** Un `CADisplayLink` calcula qué muestra está saliendo
  por el altavoz (descontando `outputLatency + ioBufferDuration`) y muestra el tick que
  está sonando, no el último calculado.

## Compilar y probar

Hace falta Xcode 26 o posterior. Desde la raíz del repositorio:

```bash
xcodebuild -project MetronomoiOS/NovaMetronome.xcodeproj -scheme NovaMetronome -configuration Release -sdk iphoneos -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
```

Pruebas del motor (en cualquier simulador de iPhone):

```bash
xcodebuild -project MetronomoiOS/NovaMetronome.xcodeproj -scheme NovaMetronome -destination "platform=iOS Simulator,name=iPhone 17" test
```

Para generar además capturas de la pantalla en tamaño iPhone SE y Pro Max, en los tres
idiomas, define la carpeta de salida:

```bash
TEST_RUNNER_SNAPSHOT_DIR=/tmp/capturas xcodebuild -project MetronomoiOS/NovaMetronome.xcodeproj -scheme NovaMetronome -destination "platform=iOS Simulator,name=iPhone 17" test -only-testing:NovaMetronomeTests/LayoutSnapshotTests
```

Las capturas de la App Store están en `AppStore/capturas/` (los textos de la ficha, en
`AppStore/ficha.md`), en tres carpetas, cada una con 3 escenas en español, inglés y portugués:

| Carpeta | Pantalla | Tamaño |
|---|---|---|
| `iphone/` | iPhone de 6,3" | 1206 × 2622 |
| `duo-cerrado/` | iPhone Duo cerrado | 1398 × 2034 |
| `duo-abierto/` | iPhone Duo abierto, en vertical | 2007 × 2853 |

Las de iPhone se dibujan con `StoreScreenshotTests`:

```bash
TEST_RUNNER_STORE_SCREENSHOT_DIR="$PWD/MetronomoiOS/AppStore/capturas/iphone" xcodebuild -project MetronomoiOS/NovaMetronome.xcodeproj -scheme NovaMetronome -destination "platform=iOS Simulator,name=iPhone 17" test -only-testing:NovaMetronomeTests/StoreScreenshotTests
```

Las del iPhone Duo se sacan del propio simulador, para que salgan tal y como las muestra el
sistema (con la cámara de la pantalla exterior a la derecha). Instala la compilación Debug en un
simulador «iPhone Duo» y, con el Duo cerrado, ejecuta:

```bash
MetronomoiOS/AppStore/capturar-duo.sh UDID_DEL_DUO 1 MetronomoiOS/AppStore/capturas/duo-cerrado
```

Después ábrelo, gíralo a vertical (la pantalla abierta es horizontal de forma natural) y ejecuta
lo mismo con la pantalla `3` y la carpeta `duo-abierto`.

## Instalarla en un iPhone

Con un Apple ID gratuito, la app firmada caduca a los **7 días**; después hay que volver a
instalarla (los ajustes guardados se conservan). Además, un Apple ID gratuito solo permite
tener 3 apps instaladas así a la vez.

### Opción A: Sideloadly (sin Xcode, desde Windows o Mac)

1. Descarga el `.ipa`: en GitHub, pestaña **Actions** → la última ejecución de
   **Compilar** → artifact **Metronomo-iOS-nativo** (es un `.zip` que contiene
   `Metronomo-iOS-nativo.ipa`).
2. Instala [Sideloadly](https://sideloadly.io). En Windows necesitas también iTunes e
   iCloud en su versión descargada de la web de Apple, no la de Microsoft Store.
3. Conecta el iPhone por cable y acepta **Confiar en este ordenador**.
4. Arrastra el `.ipa` a Sideloadly, escribe tu Apple ID y pulsa **Start**. Sideloadly firma
   la app con tu cuenta (si da conflicto con el identificador, en **Advanced options** activa
   el cambio de *Bundle ID*).
5. En el iPhone, ve a **Ajustes → General → VPN y gestión de dispositivos**, toca tu Apple ID
   y pulsa **Confiar**.
6. Desde iOS 16 hay que activar además el **Modo de desarrollador**: **Ajustes → Privacidad y
   seguridad → Modo de desarrollador**, actívalo y reinicia el iPhone.

### Opción B: Xcode con un Apple ID gratuito (en un Mac)

1. Abre `MetronomoiOS/NovaMetronome.xcodeproj` en Xcode 26 o posterior.
2. En **Xcode → Settings → Accounts**, añade tu Apple ID (se crea un equipo *Personal Team*).
3. Selecciona el target **NovaMetronome** → pestaña **Signing & Capabilities**:
   - **Team**: tu *Personal Team*.
   - **Bundle Identifier**: cámbialo por uno tuyo y único, por ejemplo
     `com.tunombre.novametronome`. Los identificadores son únicos en todo Apple: si
     `com.zindokar.novametronome` ya está registrado en otra cuenta, Xcode no te dejará
     usarlo con la tuya.
4. Conecta el iPhone, elígelo arriba como destino y pulsa **Run** (⌘R).
5. La primera vez, haz los pasos 5 y 6 de la opción A (confiar en el desarrollador y activar
   el Modo de desarrollador) y vuelve a pulsar **Run**.

## Integración continua

El job **iOS nativo (Swift, sin firmar)** de `.github/workflows/build.yml` compila en
`macos-26` sin firmar (`CODE_SIGNING_ALLOWED=NO`), empaqueta `Payload/NovaMetronome.app` en
`Metronomo-iOS-nativo.ipa` y lo sube como artifact. Ese `.ipa` sin firmar es el que se
instala con Sideloadly.
