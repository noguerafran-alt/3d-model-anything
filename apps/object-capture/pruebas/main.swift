// Corre en macOS: swiftc Escaner3D/Malla.swift pruebas/main.swift -o prueba && ./prueba
import Foundation

func exigir(_ ok: Bool, _ que: String) { if !ok { print("FALLA: \(que)"); exit(1) } }

// Tetraedro de 0,10 × 0,20 × 0,05 m, movido por un transform del padre.
let usda = """
#usda 1.0
( metersPerUnit = 1
  upAxis = "Y" )
def Xform "raiz" {
  double3 xformOp:translate = (1, 2, 3)
  uniform token[] xformOpOrder = ["xformOp:translate"]
  def Mesh "m" {
    int[] faceVertexCounts = [3, 3, 3, 3]
    int[] faceVertexIndices = [0, 2, 1, 0, 1, 3, 0, 3, 2, 1, 2, 3]
    point3f[] points = [(0, 0, 0), (0.1, 0, 0), (0, 0.2, 0), (0, 0, 0.05)]
    uniform token subdivisionScheme = "none"
  }
}
"""
let url = FileManager.default.temporaryDirectory.appendingPathComponent("prueba.usda")
try usda.write(to: url, atomically: true, encoding: .utf8)
let m = try Malla(archivo: url)
let t = m.tamano
exigir(m.indices.count == 12, "4 triángulos, hay \(m.indices.count / 3)")
exigir(abs(t.x - 0.1) < 1e-4 && abs(t.y - 0.2) < 1e-4 && abs(t.z - 0.05) < 1e-4, "medidas \(t)")

let d = m.stl(escala: 1000)
exigir(d.count == 84 + 4 * 50, "largo del STL \(d.count)")
func f(_ i: Int) -> Float { Float(bitPattern: d.subdata(in: i..<i + 4).withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }) }
var lo = [Float](repeating: .infinity, count: 3), hi = [Float](repeating: -.infinity, count: 3), volumen = 0.0
for k in 0..<4 {
  let p = (0..<3).map { v in (0..<3).map { c in f(84 + k * 50 + 12 + v * 12 + c * 4) } }
  for q in p { for c in 0..<3 { lo[c] = min(lo[c], q[c]); hi[c] = max(hi[c], q[c]) } }
  let a = p[0].map(Double.init), b = p[1].map(Double.init), c = p[2].map(Double.init)
  volumen += (a[0] * (b[1] * c[2] - b[2] * c[1]) - a[1] * (b[0] * c[2] - b[2] * c[0]) + a[2] * (b[0] * c[1] - b[1] * c[0])) / 6
}
exigir(abs(hi[0] - lo[0] - 100) < 0.1 && abs(hi[1] - lo[1] - 50) < 0.1 && abs(hi[2] - lo[2] - 200) < 0.1, "STL en mm con Z arriba")
// Positivo = caras hacia afuera; si el cambio de ejes espejara, daría negativo.
exigir(abs(volumen - 1_000_000.0 / 6) < 2000, "volumen \(volumen)")

exigir(factorCalibre(modelo: "100,0", real: "101") == 1.01, "factor con coma")
exigir(factorCalibre(modelo: "100", real: "10") == nil, "error de tipeo")
exigir(factorCalibre(modelo: "", real: "10") == nil && factorCalibre(modelo: "0", real: "10") == nil, "vacío o cero")
print("Pruebas de Malla OK")
