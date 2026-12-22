import Foundation
import ModelIO
import simd

struct ErrorMalla: LocalizedError { let errorDescription: String? }

/// Triángulos del USDZ, en metros y con Y hacia arriba. Compila también en macOS: lo usa pruebas/main.swift.
struct Malla: Sendable {
  var vertices: [SIMD3<Float>] = []
  var indices: [UInt32] = []

  init(archivo: URL) throws {
    let asset = MDLAsset(url: archivo)
    for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self) {
      guard let pos = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else { continue }
      let m = MDLTransform.globalTransform(with: mesh, atTime: 0)
      let base = UInt32(vertices.count)
      for i in 0..<mesh.vertexCount {
        let p = pos.dataStart.advanced(by: i * pos.stride).assumingMemoryBound(to: Float.self)
        let v = m * SIMD4<Float>(p[0], p[1], p[2], 1)
        vertices.append(SIMD3(v.x, v.y, v.z))
      }
      for case let sub as MDLSubmesh in mesh.submeshes ?? [] {
        guard sub.geometryType == .triangles else { throw ErrorMalla(errorDescription: "El modelo no está hecho de triángulos.") }
        let mapa = sub.indexBuffer(asIndexType: .uInt32).map()
        let ix = mapa.bytes.assumingMemoryBound(to: UInt32.self)
        for i in 0..<sub.indexCount { indices.append(base + ix[i]) }
      }
    }
    guard !indices.isEmpty, indices.count % 3 == 0, indices.allSatisfy({ Int($0) < vertices.count }) else {
      throw ErrorMalla(errorDescription: "El modelo está vacío o dañado.")
    }
  }

  var tamano: SIMD3<Float> {
    guard var lo = vertices.first else { return .zero }
    var hi = lo
    for v in vertices { lo = simd_min(lo, v); hi = simd_max(hi, v) }
    return hi - lo
  }

  func medidas(escala: Float) -> String {
    let t = tamano * escala
    return String(format: "%.1f × %.1f × %.1f mm", t.x, t.z, t.y)
  }

  /// STL binario con Z hacia arriba, como lo esperan los programas de impresión.
  func stl(escala: Float) -> Data {
    var d = Data(count: 80)
    d.reserveCapacity(84 + indices.count / 3 * 50)
    func sumar(_ x: UInt32) { withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) } }
    func sumar(_ v: SIMD3<Float>) { for c in [v.x, v.y, v.z] { sumar(c.bitPattern) } }
    sumar(UInt32(indices.count / 3))
    for t in stride(from: 0, to: indices.count, by: 3) {
      let p = (0..<3).map { k -> SIMD3<Float> in
        let v = vertices[Int(indices[t + k])] * escala
        return SIMD3(v.x, -v.z, v.y)
      }
      let n = simd_cross(p[1] - p[0], p[2] - p[0])
      let largo = simd_length(n)
      sumar(largo > 0 ? n / largo : .zero)
      p.forEach(sumar)
      d.append(contentsOf: [0, 0])
    }
    return d
  }

  func guardarSTL(escala: Float, nombre: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(nombre).stl")
    try stl(escala: escala).write(to: url, options: .atomic)
    return url
  }
}

/// real / modelo. Nil si falta un dato o la diferencia es tan grande que seguro es un error de tipeo.
func factorCalibre(modelo: String, real: String) -> Float? {
  func n(_ s: String) -> Float? { Float(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }
  guard let m = n(modelo), let r = n(real), m > 0, r > 0, (0.7...1.4).contains(r / m) else { return nil }
  return r / m
}
