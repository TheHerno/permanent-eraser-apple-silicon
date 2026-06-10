//
//  Preferences.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//

import Foundation

enum Preferences {
    private static let methodKey = "FileErasingMethod"
    private static let warnKey   = "WarnBeforeErasing"
    private static let soundKey  = "PlaySoundOnFinish"
    private static let ssdKey    = "OptimizeForSSD"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            methodKey: EraseMethod.dod7.rawValue,   // predeterminado del PE clásico
            warnKey: true,
            soundKey: true,
            ssdKey: true
        ])
    }

    /// Si está activo, en SSD internos se usa 1 sola pasada. Desactivalo para
    /// forzar el shredding completo (todas las pasadas del método) también en SSD.
    static var optimizeForSSD: Bool {
        get { UserDefaults.standard.bool(forKey: ssdKey) }
        set { UserDefaults.standard.set(newValue, forKey: ssdKey) }
    }

    static var method: EraseMethod {
        get { EraseMethod(rawValue: UserDefaults.standard.string(forKey: methodKey) ?? "") ?? .dod7 }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: methodKey) }
    }

    static var warnBeforeErasing: Bool {
        get { UserDefaults.standard.bool(forKey: warnKey) }
        set { UserDefaults.standard.set(newValue, forKey: warnKey) }
    }

    static var playSound: Bool {
        get { UserDefaults.standard.bool(forKey: soundKey) }
        set { UserDefaults.standard.set(newValue, forKey: soundKey) }
    }
}
