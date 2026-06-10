//
//  SecureEraser.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//
//  Motor de borrado seguro 100% en Swift. El PE original delegaba en el
//  binario `srm` (compilado solo para Intel y eliminado de macOS moderno) y
//  lanzaba un proceso por archivo. Aquí hacemos la sobrescritura nosotros con
//  E/S de buffer grande en un hilo de fondo: nativo arm64 y mucho más rápido.
//

import Foundation

enum EraseError: Error {
    case cancelled
    case posix(String)
}

final class SecureEraser {

    struct Progress {
        var currentItem: String
        var itemsDone: Int
        var itemsTotal: Int
        var fraction: Double   // 0.0 ... 1.0 global
    }

    enum Outcome {
        case success(itemsErased: Int)
        case partial(itemsErased: Int, failures: [(url: URL, reason: String)])
        case cancelled
    }

    // Coste nominal (en "bytes de trabajo") de las operaciones de metadatos,
    // para que archivos de 0 bytes, symlinks y carpetas también muevan la barra.
    private static let nominalCost: UInt64 = 64 * 1024
    private static let bufferSize = 4 * 1024 * 1024   // 4 MiB

    private let fm = FileManager.default
    private let queue = DispatchQueue(label: "com.edenwaith.permanenteraser.erase", qos: .userInitiated)

    private var cancelledFlag = false
    private let cancelLock = NSLock()
    var isCancelled: Bool {
        cancelLock.lock(); defer { cancelLock.unlock() }
        return cancelledFlag
    }
    func cancel() {
        cancelLock.lock(); cancelledFlag = true; cancelLock.unlock()
    }

    // Estado de progreso (solo se toca en `queue`).
    private var totalWork: UInt64 = 1
    private var doneWork: UInt64 = 0
    private var itemsTotal = 0
    private var itemsDone = 0
    private var currentItem = ""
    private var lastReport = Date.distantPast
    private var progressHandler: ((Progress) -> Void)?

    // MARK: - Modelo de trabajo

    private struct FileWork {
        let url: URL
        let size: UInt64
        let passes: [PassPattern]
    }

    // MARK: - API pública

    func erase(urls: [URL],
               method: EraseMethod,
               optimizeForSSD: Bool,
               progress: @escaping (Progress) -> Void,
               completion: @escaping (Outcome) -> Void) {

        progressHandler = progress

        queue.async { [self] in
            // 1. Recorrido previo: archivos hoja, symlinks y carpetas (a borrar al final).
            var files: [FileWork] = []
            var symlinks: [URL] = []
            var dirs: [URL] = []          // se acumulan de más profunda a menos

            for top in urls {
                // Solo reducimos a 1 pasada en SSD si el usuario lo permite.
                let onSSD = optimizeForSSD && isOnSSD(top)
                let passes = method.passes(onSSD: onSSD)
                scan(top, passes: passes, files: &files, symlinks: &symlinks, dirs: &dirs)
            }

            // 2. Cálculo del trabajo total para una barra de progreso fluida.
            totalWork = 0
            for f in files {
                totalWork += f.size * UInt64(f.passes.count) + Self.nominalCost
            }
            totalWork += UInt64(symlinks.count + dirs.count) * Self.nominalCost
            if totalWork == 0 { totalWork = 1 }
            doneWork = 0
            itemsTotal = files.count + symlinks.count
            itemsDone = 0

            var failures: [(url: URL, reason: String)] = []
            var erased = 0

            // 3. Sobrescribir y eliminar archivos.
            for f in files {
                if isCancelled { return finishCancelled(completion) }
                currentItem = f.url.lastPathComponent
                report(force: true)
                do {
                    if f.size > 0 {
                        try overwrite(fileAt: f.url, size: f.size, passes: f.passes)
                    }
                    if !obliterate(path: f.url.path, isDirectory: false) {
                        throw EraseError.posix(String(cString: strerror(errno)))
                    }
                    erased += 1
                } catch EraseError.cancelled {
                    return finishCancelled(completion)
                } catch {
                    failures.append((f.url, "\(error)"))
                }
                doneWork += Self.nominalCost
                itemsDone += 1
                report()
            }

            // 4. Eliminar symlinks (sin tocar el destino).
            for link in symlinks {
                if isCancelled { return finishCancelled(completion) }
                currentItem = link.lastPathComponent
                if obliterate(path: link.path, isDirectory: false) {
                    erased += 1
                } else {
                    failures.append((link, String(cString: strerror(errno))))
                }
                doneWork += Self.nominalCost
                itemsDone += 1
                report()
            }

            // 5. Eliminar carpetas, de la más profunda a la más superficial.
            for dir in dirs {
                if isCancelled { return finishCancelled(completion) }
                currentItem = dir.lastPathComponent
                if !obliterate(path: dir.path, isDirectory: true) {
                    failures.append((dir, String(cString: strerror(errno))))
                }
                doneWork += Self.nominalCost
                report()
            }

            doneWork = totalWork
            report(force: true)

            let outcome: Outcome = failures.isEmpty
                ? .success(itemsErased: erased)
                : .partial(itemsErased: erased, failures: failures)
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    // MARK: - Recorrido

    private func scan(_ url: URL,
                      passes: [PassPattern],
                      files: inout [FileWork],
                      symlinks: inout [URL],
                      dirs: inout [URL]) {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey]
        let values = try? url.resourceValues(forKeys: Set(keys))

        if values?.isSymbolicLink == true {
            symlinks.append(url)
            return
        }
        if values?.isDirectory == true {
            let children = (try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: keys,
                options: [])) ?? []
            for child in children {
                scan(child, passes: passes, files: &files, symlinks: &symlinks, dirs: &dirs)
            }
            // se añade DESPUÉS de los hijos => orden de más profunda a menos.
            dirs.append(url)
        } else {
            let size = UInt64(values?.fileSize ?? 0)
            files.append(FileWork(url: url, size: size, passes: passes))
        }
    }

    // MARK: - Sobrescritura

    func overwrite(fileAt url: URL, size: UInt64, passes: [PassPattern]) throws {
        // O_NOFOLLOW: si el componente final es un symlink (p. ej. swap malicioso
        // entre el escaneo y la apertura), open() falla en vez de seguir el
        // enlace y sobrescribir un archivo ajeno (defensa TOCTOU).
        let fd = open(url.path, O_WRONLY | O_NOFOLLOW)
        if fd < 0 { throw EraseError.posix(String(cString: strerror(errno))) }
        defer { close(fd) }

        // No contaminar la caché de disco con datos que vamos a descartar.
        _ = fcntl(fd, F_NOCACHE, 1)

        let buffer = UnsafeMutableRawBufferPointer.allocate(
            byteCount: Self.bufferSize, alignment: 4096)
        defer { buffer.deallocate() }
        let base = buffer.baseAddress!

        for pass in passes {
            if isCancelled { throw EraseError.cancelled }

            // Patrones fijos: se rellena una sola vez y se reutiliza el buffer.
            if !pass.isRandom { pass.fill(buffer) }

            if lseek(fd, 0, SEEK_SET) < 0 {
                throw EraseError.posix(String(cString: strerror(errno)))
            }

            var remaining = size
            while remaining > 0 {
                if isCancelled { throw EraseError.cancelled }
                let chunk = Int(min(UInt64(Self.bufferSize), remaining))

                if pass.isRandom {
                    pass.fill(UnsafeMutableRawBufferPointer(start: base, count: chunk))
                }

                var written = 0
                while written < chunk {
                    let n = write(fd, base.advanced(by: written), chunk - written)
                    if n <= 0 {
                        if errno == EINTR { continue }
                        throw EraseError.posix(String(cString: strerror(errno)))
                    }
                    written += n
                }
                remaining -= UInt64(chunk)
                doneWork += UInt64(chunk)
                report()
            }

            // Forzar la escritura física al medio al final de cada pasada.
            _ = fcntl(fd, F_FULLFSYNC, 0)
        }
    }

    /// Renombra (ofuscando el nombre en los metadatos del directorio) y elimina.
    private func obliterate(path: String, isDirectory: Bool) -> Bool {
        let parent = (path as NSString).deletingLastPathComponent
        let scrambled = (parent as NSString).appendingPathComponent(UUID().uuidString)
        var target = path
        if rename(path, scrambled) == 0 { target = scrambled }
        return isDirectory ? (rmdir(target) == 0) : (unlink(target) == 0)
    }

    // MARK: - Detección de SSD

    /// En Apple Silicon el disco interno es siempre SSD. Para volúmenes
    /// internos forzamos 1 pasada (reescribir más no aporta seguridad por
    /// copy-on-write/wear-leveling y solo desgasta). En externos (posibles HDD)
    /// respetamos el método elegido.
    private func isOnSSD(_ url: URL) -> Bool {
        let v = try? url.resourceValues(forKeys: [.volumeIsInternalKey])
        return v?.volumeIsInternal ?? false
    }

    // MARK: - Progreso

    private func report(force: Bool = false) {
        let now = Date()
        if !force && now.timeIntervalSince(lastReport) < 0.04 { return }
        lastReport = now
        let snapshot = Progress(
            currentItem: currentItem,
            itemsDone: itemsDone,
            itemsTotal: itemsTotal,
            fraction: min(1.0, Double(doneWork) / Double(totalWork)))
        let handler = progressHandler
        DispatchQueue.main.async { handler?(snapshot) }
    }

    private func finishCancelled(_ completion: @escaping (Outcome) -> Void) {
        DispatchQueue.main.async { completion(.cancelled) }
    }
}
