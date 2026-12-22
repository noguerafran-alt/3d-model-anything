import QuickLook
import RealityKit
import SwiftUI

/// Arma el modelo en el teléfono. iOS solo permite el detalle `.reduced`; el fino sale de las fotos en una Mac.
@MainActor final class Reconstruccion: ObservableObject {
  @Published var avance: Double?
  @Published var mensaje: String?
  private var sesion: PhotogrammetrySession?

  func armar(_ e: Escaneo) async {
    guard avance == nil else { return }
    avance = 0
    mensaje = nil
    UIApplication.shared.isIdleTimerDisabled = true
    // Va a un temporal: si falla, no pisa un modelo anterior.
    let temporal = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".usdz")
    defer {
      avance = nil
      sesion = nil
      UIApplication.shared.isIdleTimerDisabled = false
      try? FileManager.default.removeItem(at: temporal)
    }
    var descartadas = 0, incompleto = false, listo = false
    do {
      // ponytail: sin checkpointDirectory, tarda algo más; sumarlo si la espera molesta.
      let s = try PhotogrammetrySession(input: e.fotos, configuration: .init())
      sesion = s
      try s.process(requests: [.modelFile(url: temporal, detail: .reduced)])
      salidas: for try await salida in s.outputs {
        switch salida {
        case .requestProgress(_, let f): avance = f
        case .requestComplete: listo = true
        case .requestError(_, let error): throw error
        case .invalidSample, .skippedSample: descartadas += 1
        case .stitchingIncomplete: incompleto = true
        case .processingCancelled: mensaje = "Cancelado. Las fotos siguen guardadas."; return
        case .processingComplete: break salidas
        default: break
        }
      }
      guard listo else { mensaje = "No salió ningún modelo. Las fotos siguen guardadas."; return }
      if e.tieneModelo { try FileManager.default.removeItem(at: e.modelo) }
      try FileManager.default.moveItem(at: temporal, to: e.modelo)
      if incompleto { mensaje = "Ojo: no se pudieron unir todas las fotos. Al modelo le puede faltar una parte." }
      else if descartadas > 0 { mensaje = "Modelo listo. No se usaron \(descartadas) fotos." }
    } catch {
      mensaje = "No se pudo armar: \(error.localizedDescription) Las fotos siguen guardadas."
    }
  }

  func cancelar() { sesion?.cancel() }
}

struct Compartible: Identifiable { let url: URL; var id: URL { url } }

struct DetalleView: View {
  let escaneo: Escaneo
  @StateObject private var rec = Reconstruccion()
  @State private var malla: Malla?
  @State private var vista: URL?
  @State private var compartir: Compartible?
  @State private var enModelo = ""
  @State private var conCalibre = ""
  @State private var ocupado = false
  @State private var error: String?

  private var factor: Float? { factorCalibre(modelo: enModelo, real: conCalibre) }

  var body: some View {
    List {
      Section("Modelo") {
        if let a = rec.avance {
          ProgressView(value: a) { Text("Armando el modelo… \(Int(a * 100)) %. Dejá la app abierta.") }
          Button("Cancelar", role: .destructive) { rec.cancelar() }
        } else {
          if escaneo.tieneModelo { Button("Ver en 3D") { vista = escaneo.modelo } }
          Button(escaneo.tieneModelo ? "Volver a armarlo" : "Armar el modelo") {
            Task { await rec.armar(escaneo); await cargar() }
          }
        }
        if let m = rec.mensaje { Text(m).foregroundStyle(.secondary) }
      }
      if let malla, rec.avance == nil {
        Section {
          LabeledContent("Ancho × fondo × alto", value: malla.medidas(escala: 1000 * (factor ?? 1)))
          LabeledContent("Triángulos", value: "\(malla.indices.count / 3)")
          TextField("Una medida del modelo, en mm", text: $enModelo).keyboardType(.decimalPad)
          TextField("La misma con calibre, en mm", text: $conCalibre).keyboardType(.decimalPad)
          if !conCalibre.isEmpty {
            Text(factor.map { "Corrección: \(String(format: "%+.2f", ($0 - 1) * 100)) %" } ?? "Revisá las medidas: no coinciden ni de cerca.")
              .foregroundStyle(factor == nil ? .red : .secondary)
          }
        } header: { Text("Medidas") } footer: {
          Text("El alto es la medida más confiable para corregir. La corrección se aplica al STL, no al USDZ.")
        }
        Section("Compartir el modelo") {
          Button("STL en milímetros, para imprimir") {
            preparar { try malla.guardarSTL(escala: 1000 * (factor ?? 1), nombre: escaneo.id) }
          }.disabled(!conCalibre.isEmpty && factor == nil)
          Button("USDZ con color") { compartir = Compartible(url: escaneo.modelo) }
        }
      }
      Section {
        Button("Compartir las fotos (ZIP)") { preparar { try comprimir(escaneo.fotos, nombre: escaneo.id) } }
          .disabled(rec.avance != nil)
      } header: { Text("Máxima precisión") } footer: {
        Text("El iPhone arma un modelo de calidad reducida. Con estas \(escaneo.cantidadFotos) fotos, una Mac arma el detallado.")
      }
    }
    .disabled(ocupado)
    .overlay { if ocupado { ProgressView("Preparando…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
    .navigationTitle(escaneo.id)
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(rec.avance != nil)
    .quickLookPreview($vista)
    .sheet(item: $compartir) { HojaCompartir(url: $0.url) }
    .alert("No se pudo", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("Cerrar", role: .cancel) {}
    } message: { Text(error ?? "") }
    .task { await cargar() }
  }

  private func cargar() async {
    guard escaneo.tieneModelo else { return }
    let url = escaneo.modelo
    do {
      let m = try await Task.detached { try Malla(archivo: url) }.value
      malla = m
      conCalibre = "" // la cota anterior puede no ser el alto
      enModelo = String(format: "%.1f", m.tamano.y * 1000)
    } catch { self.error = "No se pudieron leer las medidas: \(error.localizedDescription)" }
  }

  private func preparar(_ trabajo: @escaping @Sendable () throws -> URL) {
    ocupado = true
    Task {
      defer { ocupado = false }
      do { compartir = Compartible(url: try await Task.detached(operation: trabajo).value) }
      catch { self.error = error.localizedDescription }
    }
  }
}

/// Zip de una carpeta sin recomprimir las fotos: conservan la profundidad y la escala.
func comprimir(_ carpeta: URL, nombre: String) throws -> URL {
  let destino = FileManager.default.temporaryDirectory.appendingPathComponent("\(nombre) fotos.zip")
  try? FileManager.default.removeItem(at: destino)
  var errorCoord: NSError?
  var resultado: Result<Void, Error> = .success(())
  NSFileCoordinator().coordinate(readingItemAt: carpeta, options: .forUploading, error: &errorCoord) { zip in
    resultado = Result { try FileManager.default.moveItem(at: zip, to: destino) }
  }
  if let errorCoord { throw errorCoord }
  try resultado.get()
  return destino
}

struct HojaCompartir: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [url], applicationActivities: nil)
  }
  func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
