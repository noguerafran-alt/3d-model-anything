import RealityKit
import SwiftUI

/// Guía la captura: elegir el objeto, varias vueltas a distinta altura y, si se puede, darlo vuelta.
struct CapturaView: View {
  let sesion: ObjectCaptureSession
  let alSalir: () -> Void

  @State private var estado: ObjectCaptureSession.CaptureState = .initializing
  @State private var avisos: Set<ObjectCaptureSession.Feedback> = []
  @State private var fotos = 0
  @State private var vueltaCompleta = false
  @State private var vuelta = 1
  @State private var sinMesa = false
  @State private var dandoVuelta = false
  @State private var confirmaSalir = false
  @State private var saliendo = false

  var body: some View {
    ZStack {
      ObjectCaptureView(session: sesion).ignoresSafeArea()
      VStack(spacing: 12) {
        HStack {
          Button("Salir") { confirmaSalir = true }.disabled(saliendo || estado == .finishing)
          Spacer()
          Text("\(fotos) fotos").monospacedDigit()
        }
        .buttonStyle(.bordered)
        Spacer()
        VStack(spacing: 10) {
          Text(instruccion).font(.headline).multilineTextAlignment(.center)
          ForEach(avisos.compactMap(texto).sorted(), id: \.self) { Text($0).font(.subheadline).foregroundStyle(.orange) }
          controles
        }
        .padding().frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
      }
      .padding()
    }
    .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    .task {
      estado = sesion.state
      for await e in sesion.stateUpdates {
        estado = e
        switch e {
        case .completed: alSalir(); return
        case .failed where saliendo: alSalir(); return
        default: break
        }
      }
    }
    .task { for await a in sesion.feedbackUpdates { avisos = a } }
    .task { for await n in sesion.numberOfShotsTakenUpdates { fotos = n } }
    .task { for await c in sesion.userCompletedScanPassUpdates { vueltaCompleta = c } }
    .confirmationDialog("¿Salir? Las fotos ya sacadas quedan guardadas.", isPresented: $confirmaSalir, titleVisibility: .visible) {
      Button("Salir", role: .destructive) { salir() }
    }
    .alert("Da vuelta el objeto", isPresented: $dandoVuelta) {
      Button("Ya está") { sesion.beginNewScanPassAfterFlip(); sesion.resume(); vuelta = 1 }
      Button("Cancelar", role: .cancel) { sesion.resume() }
    } message: {
      Text("Apoyalo sobre otra cara, sin mover la mesa. La cámara está en pausa.")
    }
  }

  /// Espera el estado final antes de cerrar: hasta ahí puede haber fotos escribiéndose.
  private func salir() {
    if case .failed = estado { alSalir(); return }
    saliendo = true
    if estado == .capturing && fotos > 0 { sesion.finish() } else { sesion.cancel() }
  }

  private var instruccion: String {
    if saliendo { return "Guardando y cerrando…" }
    switch estado {
    case .initializing: return "Preparando la cámara…"
    case .ready: return sinMesa ? "No encuentro la mesa. Alejate un poco y apuntá al objeto desde arriba." : "Poné el objeto en el centro."
    case .detecting: return "Ajustá la caja para que encierre todo el objeto, sin la mesa."
    case .capturing:
      if vueltaCompleta { return "Vuelta completa. Para más precisión, hacé tres a distinta altura." }
      switch vuelta {
      case 1: return "Vuelta 1: caminá despacio alrededor, a la altura del objeto."
      case 2: return "Vuelta 2: más arriba, mirando en diagonal."
      default: return "Vuelta \(vuelta): casi desde arriba."
      }
    case .finishing: return "Guardando las fotos…"
    case .completed: return "Listo."
    case .failed(let e): return "La captura falló: \(e.localizedDescription)"
    @unknown default: return ""
    }
  }

  @ViewBuilder private var controles: some View {
    switch estado {
    case .ready:
      Button("Elegir este objeto") { sinMesa = !sesion.startDetecting() }.buttonStyle(.borderedProminent)
    case .detecting:
      HStack {
        Button("Elegir otro") { sesion.resetDetection() }.buttonStyle(.bordered)
        Button("Empezar") { sesion.startCapturing() }.buttonStyle(.borderedProminent)
      }
    case .capturing:
      if vueltaCompleta {
        Button("Otra vuelta, más alta") { sesion.beginNewScanPass(); vuelta += 1 }.buttonStyle(.borderedProminent)
        Button("Dar vuelta el objeto") { sesion.pause(); dandoVuelta = true }.buttonStyle(.bordered)
      }
      HStack {
        Button("Foto de detalle") { if sesion.canRequestImageCapture { sesion.requestImageCapture() } }.buttonStyle(.bordered)
        Button("Terminar") { sesion.finish() }.buttonStyle(.bordered)
      }
    default: EmptyView()
    }
  }

  private func texto(_ a: ObjectCaptureSession.Feedback) -> String? {
    switch a {
    case .environmentLowLight: return "Hay poca luz: baja la precisión."
    case .environmentTooDark: return "Está muy oscuro: no saca fotos."
    case .movingTooFast: return "Más despacio."
    case .objectNotDetected: return "No lo reconozco: ajustá la caja a mano."
    case .objectNotFlippable: return "Este objeto no conviene darlo vuelta: hacé más vueltas."
    case .objectTooClose: return "Alejate un poco."
    case .objectTooFar: return "Acercate."
    case .outOfFieldOfView: return "El objeto se salió de cuadro."
    default: return nil // overCapturing es a propósito
    }
  }
}
