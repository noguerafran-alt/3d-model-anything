// Modelo de máxima precisión con las fotos del iPhone, en una Mac.
//   swiftc -O -parse-as-library reconstruir.swift -o reconstruir
//   ./reconstruir                      dice si esta Mac sirve
//   ./reconstruir Fotos salida         detalle raw (hasta 30 M de triángulos), OBJ + texturas
//   ./reconstruir Fotos salida full    detalle full (hasta 250 mil)
import Foundation
import RealityKit

@main struct Reconstruir {
  static func main() async {
    let a = CommandLine.arguments
    print("Object Capture en esta Mac: \(PhotogrammetrySession.isSupported ? "SI" : "NO")")
    guard a.count >= 3 else { return }
    guard PhotogrammetrySession.isSupported else { exit(1) }
    do {
      let salida = URL(fileURLWithPath: a[2], isDirectory: true)
      try FileManager.default.createDirectory(at: salida, withIntermediateDirectories: true)
      let s = try PhotogrammetrySession(input: URL(fileURLWithPath: a[1], isDirectory: true), configuration: .init())
      try s.process(requests: [.modelFile(url: salida, detail: a.count > 3 && a[3] == "full" ? .full : .raw)])
      var listo = false
      for try await o in s.outputs {
        switch o {
        case .requestProgress(_, let f): print("\(Int(f * 100)) %")
        case .invalidSample(let id, let motivo): print("Foto \(id) descartada: \(motivo)")
        case .skippedSample(let id): print("Foto \(id) sin usar")
        case .automaticDownsampling: print("Ojo: por falta de memoria se achicaron las fotos; baja la precisión.")
        case .stitchingIncomplete: print("Ojo: no se unieron todas las fotos.")
        case .requestError(_, let e): throw e
        case .requestComplete: listo = true
        case .processingComplete: print(listo ? "Listo: \(salida.path)" : "No salió ningún modelo."); exit(listo ? 0 : 1)
        default: break
        }
      }
      exit(1)
    } catch { print("ERROR: \(error.localizedDescription)"); exit(1) }
  }
}
