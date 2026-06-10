// Arnés de prueba del motor de borrado (no forma parte de la app).
import Foundation

let fm = FileManager.default
let root = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("PE_test_\(UUID().uuidString)")
try! fm.createDirectory(at: root, withIntermediateDirectories: true)

// 1. Archivo normal
let f1 = root.appendingPathComponent("documento.txt")
try! Data(repeating: 0x41, count: 5_000_000).write(to: f1)   // 5 MB

// 2. Archivo de 0 bytes
let f2 = root.appendingPathComponent("vacio.dat")
fm.createFile(atPath: f2.path, contents: Data())

// 3. Carpeta anidada con archivos
let sub = root.appendingPathComponent("carpeta/sub")
try! fm.createDirectory(at: sub, withIntermediateDirectories: true)
try! Data(repeating: 0x42, count: 1_000_000).write(to: sub.appendingPathComponent("a.bin"))
try! Data(repeating: 0x43, count: 200_000).write(to: root.appendingPathComponent("carpeta/b.bin"))

// 4. Symlink que apunta a un archivo que NO se debe borrar
let keepDir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("PE_keep_\(UUID().uuidString)")
try! fm.createDirectory(at: keepDir, withIntermediateDirectories: true)
let target = keepDir.appendingPathComponent("NO_BORRAR.txt")
try! "intacto".data(using: .utf8)!.write(to: target)
let link = root.appendingPathComponent("enlace")
try! fm.createSymbolicLink(at: link, withDestinationURL: target)

let toErase = [f1, f2, root.appendingPathComponent("carpeta"), link]

print("Antes: existe root =", fm.fileExists(atPath: root.path))

// ===== PRUEBA DE SHREDDING: demostrar que los bytes se sobrescriben =====
print("\n--- Prueba de shredding (sobrescritura real) ---")
let proofFile = root.appendingPathComponent("proof.bin")
try! Data(repeating: 0xAB, count: 1_000_000).write(to: proofFile)  // 1MB de 0xAB
let before = try! Data(contentsOf: proofFile)
// overwrite NO borra el archivo: solo sobrescribe, así podemos leerlo de vuelta.
try! SecureEraser().overwrite(fileAt: proofFile, size: 1_000_000,
                              passes: EraseMethod.dod7.passes(onSSD: false))
let after = try! Data(contentsOf: proofFile)
let unchanged = zip(before, after).filter { $0 == $1 }.count
func hex(_ d: Data) -> String { d.prefix(12).map { String(format: "%02X", $0) }.joined(separator: " ") }
print("  bytes ANTES:   \(hex(before))")
print("  bytes DESPUÉS: \(hex(after))")
print("  sin cambiar: \(unchanged)/\(before.count) (\(String(format: "%.3f", Double(unchanged)/Double(before.count)*100))%)")
print("  => SHREDDING \(unchanged < before.count / 100 ? "OK (contenido destruido)" : "FALLÓ")")
try? fm.removeItem(at: proofFile)

let eraser = SecureEraser()
var finished = false
eraser.erase(urls: toErase, method: .dod3, optimizeForSSD: false,
    progress: { p in
        if p.itemsTotal > 0 {
            print(String(format: "  %.0f%%  (%d/%d)  %@",
                         p.fraction * 100, p.itemsDone, p.itemsTotal, p.currentItem))
        }
    },
    completion: { outcome in
        switch outcome {
        case .success(let n):       print("RESULTADO: success, \(n) elementos")
        case .partial(let n, let f): print("RESULTADO: parcial, \(n) ok, fallos: \(f)")
        case .cancelled:            print("RESULTADO: cancelado")
        }
        finished = true
    })

// Bombear el RunLoop hasta que termine (los callbacks vienen al hilo principal).
while !finished && RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1)) {}

print("\n--- Verificación ---")
print("documento.txt borrado:", !fm.fileExists(atPath: f1.path))
print("vacio.dat borrado:    ", !fm.fileExists(atPath: f2.path))
print("carpeta borrada:      ", !fm.fileExists(atPath: root.appendingPathComponent("carpeta").path))
print("enlace borrado:       ", !fm.fileExists(atPath: link.path))
print("DESTINO del symlink intacto:", fm.fileExists(atPath: target.path),
      "(contenido:", (try? String(contentsOf: target, encoding: .utf8)) ?? "??", ")")

// Limpieza del directorio de prueba restante
try? fm.removeItem(at: root)
try? fm.removeItem(at: keepDir)
