//
//  EraseMethod.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//
//  Define los métodos de sobrescritura y los patrones de cada pasada.
//  Equivalente moderno y en Swift puro de lo que el original delegaba al
//  binario `srm` (que venía compilado solo para Intel).
//

import Foundation

/// Patrón de una pasada de sobrescritura.
enum PassPattern {
    case zero          // 0x00
    case one           // 0xFF
    case fixed(UInt8)  // byte fijo
    case random        // bytes aleatorios

    /// Rellena el buffer con el patrón de esta pasada.
    func fill(_ buffer: UnsafeMutableRawBufferPointer) {
        switch self {
        case .zero:
            memset(buffer.baseAddress, 0x00, buffer.count)
        case .one:
            memset(buffer.baseAddress, 0xFF, buffer.count)
        case .fixed(let b):
            memset(buffer.baseAddress, Int32(b), buffer.count)
        case .random:
            arc4random_buf(buffer.baseAddress, buffer.count)
        }
    }

    var isRandom: Bool {
        if case .random = self { return true }
        return false
    }
}

/// Métodos de borrado, espejo de las opciones del Permanent Eraser original.
/// El rawValue es un identificador estable (se persiste en UserDefaults);
/// el texto visible sale de `displayName`/`detail`, localizados.
enum EraseMethod: String, CaseIterable {
    case fast    = "fast"
    case dod3    = "dod3"
    case dod7    = "dod7"
    case gutmann = "gutmann"

    /// Nombre visible en la UI.
    var displayName: String {
        switch self {
        case .fast:    return NSLocalizedString("Fast (1 pass)", comment: "Erase method name")
        case .dod3:    return NSLocalizedString("DoD 3-pass", comment: "Erase method name")
        case .dod7:    return NSLocalizedString("DoD 7-pass (5220.22-M)", comment: "Erase method name")
        case .gutmann: return NSLocalizedString("Gutmann 35-pass", comment: "Erase method name")
        }
    }

    /// Texto descriptivo para la UI de preferencias.
    var detail: String {
        switch self {
        case .fast:    return NSLocalizedString("One pass. Recommended for SSDs (fast, no unnecessary wear).", comment: "Erase method detail")
        case .dod3:    return NSLocalizedString("Zeros, ones and random. DoD 5220.22-M standard.", comment: "Erase method detail")
        case .dod7:    return NSLocalizedString("Seven passes. DoD 5220.22-M ECE standard. Classic PE default.", comment: "Erase method detail")
        case .gutmann: return NSLocalizedString("Thirty-five passes (Gutmann). The most thorough and the slowest.", comment: "Erase method detail")
        }
    }

    /// Secuencia de pasadas para discos NO SSD. En SSD se fuerza una sola
    /// pasada (ver `passes(onSSD:)`), igual que hacía el PE original.
    private var fullPasses: [PassPattern] {
        switch self {
        case .fast:
            return [.random]
        case .dod3:
            // DoD 5220.22-M: un carácter, su complemento y aleatorio.
            return [.zero, .one, .random]
        case .dod7:
            // DoD 5220.22-M ECE (7 pasadas).
            return [.random, .zero, .one, .random, .zero, .one, .random]
        case .gutmann:
            return EraseMethod.gutmannPatterns
        }
    }

    /// Pasadas efectivas. En SSD basta una pasada: por copy-on-write y
    /// wear-leveling, reescribir N veces no garantiza borrar los bloques
    /// físicos originales y solo añade desgaste.
    func passes(onSSD: Bool) -> [PassPattern] {
        if onSSD { return [.random] }
        return fullPasses
    }

    /// Los 35 patrones del método Gutmann: 4 aleatorios, 27 fijos y 4 aleatorios.
    private static let gutmannPatterns: [PassPattern] = {
        var patterns: [PassPattern] = [.random, .random, .random, .random]
        let fixed: [UInt8] = [
            0x55, 0xAA, 0x92, 0x49, 0x24, 0x00, 0x11, 0x22, 0x33, 0x44,
            0x55, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE,
            0xFF, 0x92, 0x49, 0x24, 0x6D, 0xB6, 0xDB
        ]
        patterns.append(contentsOf: fixed.map { PassPattern.fixed($0) })
        patterns.append(contentsOf: [.random, .random, .random, .random])
        return patterns
    }()
}
