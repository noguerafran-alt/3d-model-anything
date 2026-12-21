import AVFoundation
import RealityKit
import SwiftUI

@main
struct Escaner3DApp: App {
  var body: some SwiftUI.Scene { WindowGroup { InicioView() } }
}

/// Una carpeta por escaneo en Documents: Fotos/ (originales, con profundidad) y modelo.usdz.
struct Escaneo: Identifiable, Hashable {
  let carpeta: URL
  var id: String { carpeta.lastPathComponent }
  var fotos: URL { carpeta.appendingPathComponent("Fotos", isDirectory: true) }
  var modelo: URL { carpeta.appendingPathComponent("modelo.usdz") }
  var tieneModelo: Bool { FileManager.default.fileExists(atPath: modelo.path) }
  var cantidadFotos: Int {
    ((try? FileManager.default.contentsOfDirectory(atPath: fotos.path)) ?? [])
      .filter { $0.lowercased().hasSuffix(".heic") }.count
  }

  static func nuevo() throws -> Escaneo {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH.mm.ss"
    let e = Escaneo(carpeta: URL.documentsDirectory.appendingPathComponent(f.string(from: Date()), isDirectory: true))
    try FileManager.default.createDirectory(at: e.fotos, withIntermediateDirectories: true)
    return e
  }

  static func todos() -> [Escaneo] {
    let urls = (try? FileManager.default.contentsOfDirectory(at: .documentsDirectory, includingPropertiesForKeys: nil)) ?? []
    return urls.map(Escaneo.init(carpeta:))
      .filter { FileManager.default.fileExists(atPath: $0.fotos.path) }
      .sorted { $0.id > $1.id }
  }
}

struct CapturaEnCurso: Identifiable {
  let id = UUID()
  let escaneo: Escaneo
  let sesion: ObjectCaptureSession
}

struct InicioView: View {
  @State private var escaneos: [Escaneo] = []
  @State private var ruta: [Escaneo] = []
  @State private var captura: CapturaEnCurso?
  @State private var recienHecho: Escaneo?
  @State private var aBorrar: Escaneo?
  @State private var error: String?

  var body: some View {
    NavigationStack(path: $ruta) {
      List {
        Section {
          Button { Task { await empezar() } } label: {
            Label("Escanear un objeto", systemImage: "cube.transparent").font(.headline)
          }
          .disabled(!ObjectCaptureSession.isSupported)
        } footer: {
          Text(ObjectCaptureSession.isSupported
            ? "Apoyalo en una mesa con dibujo o papel de diario, con luz pareja y lugar para dar la vuelta. No sirve para vidrio, espejos ni piezas muy brillantes."
            : "Este equipo no puede escanear: hace falta un iPhone o iPad con LiDAR y chip A14 o superior.")
        }
        Section("Escaneos") {
          if escaneos.isEmpty { Text("Todavía no hay ninguno.").foregroundStyle(.secondary) }
          ForEach(escaneos) { e in
            NavigationLink(value: e) {
              VStack(alignment: .leading) {
                Text(e.id)
                Text("\(e.cantidadFotos) fotos · \(e.tieneModelo ? "modelo listo" : "sin modelo")")
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
            .swipeActions { Button("Borrar", role: .destructive) { aBorrar = e } }
          }
        }
      }
      .navigationTitle("Escáner 3D")
      .navigationDestination(for: Escaneo.self) { DetalleView(escaneo: $0) }
      .onAppear { escaneos = Escaneo.todos() }
    }
    // El detalle se abre recién con la cámara cerrada: capturar y reconstruir juntos no entra en memoria.
    .fullScreenCover(item: $captura, onDismiss: {
      escaneos = Escaneo.todos()
      if let e = recienHecho { ruta = [e] }
      recienHecho = nil
    }) { c in
      CapturaView(sesion: c.sesion) {
        // Sin fotos no hay nada que conservar.
        if c.escaneo.cantidadFotos == 0 { try? FileManager.default.removeItem(at: c.escaneo.carpeta) } else { recienHecho = c.escaneo }
        captura = nil
      }
    }
    .confirmationDialog("¿Borrar el escaneo con sus fotos? No se puede deshacer.",
                        isPresented: Binding(get: { aBorrar != nil }, set: { if !$0 { aBorrar = nil } }),
                        titleVisibility: .visible, presenting: aBorrar) { e in
      Button("Borrar", role: .destructive) {
        do { try FileManager.default.removeItem(at: e.carpeta) } catch { self.error = error.localizedDescription }
        escaneos = Escaneo.todos()
      }
    }
    .alert("No se pudo", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("Cerrar", role: .cancel) {}
    } message: { Text(error ?? "") }
  }

  private func empezar() async {
    guard captura == nil else { return }
    guard await AVCaptureDevice.requestAccess(for: .video) else {
      error = "Falta el permiso de cámara. Activalo en Ajustes › Escáner 3D."
      return
    }
    do {
      let escaneo = try Escaneo.nuevo()
      let sesion = ObjectCaptureSession()
      var config = ObjectCaptureSession.Configuration()
      // Más fotos que las que usa el teléfono: las aprovecha la reconstrucción fina en una Mac.
      config.isOverCaptureEnabled = true
      sesion.start(imagesDirectory: escaneo.fotos, configuration: config)
      captura = CapturaEnCurso(escaneo: escaneo, sesion: sesion)
    } catch { self.error = error.localizedDescription }
  }
}
