//
//  ServiceProvider.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//
//  Integra "Borrar de forma segura" en el menú contextual del Finder mediante
//  el mecanismo de Servicios de macOS (NSServices, declarado en Info.plist).
//  Al hacer clic derecho sobre archivos/carpetas → Servicios → Borrar de forma
//  segura, el Finder envía las URLs por el pasteboard y aquí las encaminamos al
//  mismo flujo de borrado de la app.
//

import AppKit

final class ServiceProvider: NSObject {

    var onFiles: (([URL]) -> Void)?

    /// Selector resultante: `eraseFiles:userData:error:` (coincide con NSMessage).
    @objc func eraseFiles(_ pboard: NSPasteboard,
                          userData: String?,
                          error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        var urls: [URL] = []

        // Finder envía NSFilenamesPboardType (lista de rutas) para servicios
        // declarados con NSSendTypes; otros emisores pueden mandar file-URLs.
        let filenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let paths = pboard.propertyList(forType: filenamesType) as? [String] {
            urls = paths.map { URL(fileURLWithPath: $0) }
        } else {
            let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
            urls = (pboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
        }

        guard !urls.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onFiles?(urls)
        }
    }
}
