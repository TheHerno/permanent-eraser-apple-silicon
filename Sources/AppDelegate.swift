//
//  AppDelegate.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSSoundDelegate {

    private let mainWC = MainWindowController()
    private lazy var prefsWC = PreferencesWindowController()

    private var launched = false
    private var pendingAtLaunch: [URL] = []
    private var pendingViaService = false
    private var batchQueue: [[URL]] = []
    private var isErasing = false
    private var currentEraser: SecureEraser?
    private var serviceProvider: ServiceProvider?   // retención fuerte (NSApp no lo retiene)

    // Política "lanzador": si la app se ABRIÓ para atender un drop al Dock o el
    // menú contextual, se cierra al terminar. Si ya estaba abierta, queda abierta.
    private let launchTime = Date()
    private var firstJobDecided = false
    private var quitAfterQueue = false

    private lazy var shredderSound: NSSound? = {
        guard let url = Bundle.main.url(forResource: "Shredder", withExtension: "aiff") else { return nil }
        let sound = NSSound(contentsOf: url, byReference: true)
        sound?.delegate = self
        return sound
    }()

    // MARK: - Ciclo de vida

    func applicationWillFinishLaunching(_ notification: Notification) {
        Preferences.registerDefaults()
        buildMenu()

        // Registrar el Servicio del menú contextual lo antes posible, para poder
        // recibir su evento incluso si llega durante el arranque en frío.
        // Registro explícito del puerto: debe coincidir EXACTO con el NSPortName
        // del Info.plist ("Permanent Eraser"). El registro automático de AppKit
        // usaría el nombre del proceso ("PermanentEraser", sin espacio) y los
        // clics del menú no llegarían nunca a la app.
        let provider = ServiceProvider()
        provider.onFiles = { [weak self] urls in self?.incomingFromService(urls) }
        NSRegisterServicesProvider(provider, "Permanent Eraser")
        serviceProvider = provider
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        mainWC.onFilesDropped = { [weak self] urls in self?.incomingWhileRunning(urls) }
        mainWC.onOpen = { [weak self] in self?.openPanel() }
        mainWC.onCancel = { [weak self] in self?.currentEraser?.cancel() }

        NSUpdateDynamicServices()
        mainWC.showWindow()

        if !pendingAtLaunch.isEmpty {
            // La app se lanzó para atender un drop al Dock / Servicio: cerrar al terminar.
            decideQuitPolicy(viaLaunch: true, fromService: pendingViaService)
            let urls = pendingAtLaunch
            pendingAtLaunch.removeAll()
            enqueue(urls)
        } else {
            mainWC.apply(.idle)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard isErasing else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Hay un borrado en curso"
        alert.informativeText = "Si salís ahora, el borrado se detendrá. Los archivos ya sobrescritos no se pueden recuperar."
        alert.addButton(withTitle: "Salir igual")
        alert.addButton(withTitle: "Seguir borrando")
        if alert.runModal() == .alertFirstButtonReturn {
            currentEraser?.cancel()
            return .terminateNow
        }
        return .terminateCancel
    }

    // MARK: - Apertura de archivos (drag al Dock, "Abrir con", etc.)

    func application(_ application: NSApplication, open urls: [URL]) {
        if launched {
            incomingWhileRunning(urls)   // drop al Dock con la app ya abierta → queda abierta
        } else {
            pendingAtLaunch.append(contentsOf: urls)
        }
    }

    // MARK: - Entradas de trabajo

    /// Servicio del menú contextual del Finder.
    private func incomingFromService(_ urls: [URL]) {
        if launched {
            decideQuitPolicy(viaLaunch: false, fromService: true)
            enqueue(urls)
        } else {
            pendingAtLaunch.append(contentsOf: urls)
            pendingViaService = true
        }
    }

    /// Interacciones con la app ya en marcha: drop al Dock estando abierta,
    /// arrastre a la ventana o el panel Abrir… → la app queda abierta.
    private func incomingWhileRunning(_ urls: [URL]) {
        decideQuitPolicy(viaLaunch: false, fromService: false)
        enqueue(urls)
    }

    /// Decide UNA sola vez (con el primer trabajo) si la app debe cerrarse al
    /// vaciar la cola: drop/Servicio que provocó el arranque → cerrar.
    private func decideQuitPolicy(viaLaunch: Bool, fromService: Bool) {
        guard !firstJobDecided else { return }
        firstJobDecided = true
        if viaLaunch {
            quitAfterQueue = true
        } else if fromService && Date().timeIntervalSince(launchTime) < 5.0 {
            quitAfterQueue = true   // arranque en frío por el menú contextual
        } else {
            quitAfterQueue = false  // la app ya estaba abierta
        }
    }

    private func enqueue(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        batchQueue.append(urls)
        processNextIfIdle()
    }

    private func processNextIfIdle() {
        guard !isErasing, !batchQueue.isEmpty else { return }
        let batch = batchQueue.removeFirst()
        confirmAndErase(batch)
    }

    /// Cierra la app si fue lanzada para un trabajo y ya no queda nada por hacer.
    private func attemptQuit() {
        if quitAfterQueue && !isErasing && batchQueue.isEmpty {
            NSApp.terminate(nil)
        }
    }

    private func confirmAndErase(_ urls: [URL]) {
        mainWC.showWindow()
        if Preferences.warnBeforeErasing {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = urls.count == 1
                ? "¿Borrar “\(urls[0].lastPathComponent)” de forma permanente?"
                : "¿Borrar \(urls.count) elementos de forma permanente?"
            alert.informativeText = "Esta acción no se puede deshacer: los datos se sobrescriben y luego se eliminan."
            alert.addButton(withTitle: "Borrar")
            alert.addButton(withTitle: "Cancelar")
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "No volver a preguntar"
            let response = alert.runModal()
            if alert.suppressionButton?.state == .on { Preferences.warnBeforeErasing = false }
            guard response == .alertFirstButtonReturn else {
                processNextIfIdle()
                attemptQuit()   // si se lanzó solo para esto y no hay más, cerrar
                return
            }
        }
        startErase(urls)
    }

    private func startErase(_ urls: [URL]) {
        isErasing = true
        mainWC.apply(.erasing)
        let eraser = SecureEraser()
        currentEraser = eraser
        let method = Preferences.method
        eraser.erase(urls: urls, method: method, optimizeForSSD: Preferences.optimizeForSSD,
            progress: { [weak self] p in
                self?.mainWC.update(p)
                self?.updateBadge(remaining: max(0, p.itemsTotal - p.itemsDone))
            },
            completion: { [weak self] outcome in
                self?.finishErase(outcome)
            })
    }

    private func finishErase(_ outcome: SecureEraser.Outcome) {
        currentEraser = nil
        isErasing = false
        NSApp.dockTile.badgeLabel = nil

        var hasFailures = false
        var isCancelled = false
        switch outcome {
        case .success(let n):
            mainWC.showResult(title: "Listo",
                detail: "\(n) \(n == 1 ? "elemento borrado" : "elementos borrados") de forma segura.")
        case .partial(let n, let failures):
            hasFailures = true
            mainWC.showResult(title: "Borrado parcial",
                detail: "\(n) borrado(s); \(failures.count) no se pudo(ieron) borrar.")
        case .cancelled:
            isCancelled = true
            mainWC.showResult(title: "Cancelado", detail: "El borrado se canceló.")
        }

        // Arrancar el siguiente lote si quedó alguno en cola.
        processNextIfIdle()
        if isErasing { return }   // hay otro lote en curso; el cierre se decide al terminarlo

        let willQuit = quitAfterQueue && batchQueue.isEmpty && !hasFailures
        let shouldPlay = Preferences.playSound && !isCancelled

        if willQuit {
            // Comportamiento "lanzador": sonar (si corresponde) y cerrar la app.
            if shouldPlay, let s = shredderSound {
                playDone()  // al terminar el sonido, el delegate llama a attemptQuit()
                let fallback = s.duration + 0.6
                DispatchQueue.main.asyncAfter(deadline: .now() + fallback) { [weak self] in self?.attemptQuit() }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.attemptQuit() }
            }
        } else {
            // La app estaba abierta: queda abierta.
            if shouldPlay { playDone() }
            if case .partial(_, let failures) = outcome { reportFailures(failures) }
        }
    }

    // El sonido terminó: si la app fue lanzada para un trabajo, cerrarla ahora.
    func sound(_ sound: NSSound, didFinishPlaying flag: Bool) {
        attemptQuit()
    }

    private func reportFailures(_ failures: [(url: URL, reason: String)]) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Algunos elementos no se pudieron borrar"
        let lines = failures.prefix(8).map { "• \($0.url.lastPathComponent): \($0.reason)" }
        var text = lines.joined(separator: "\n")
        if failures.count > 8 { text += "\n… y \(failures.count - 8) más." }
        text += "\n\nSuele deberse a permisos. Probá con archivos de tu propiedad o concedé acceso en Ajustes › Privacidad y seguridad."
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func updateBadge(remaining: Int) {
        NSApp.dockTile.badgeLabel = remaining > 0 ? "\(remaining)" : nil
    }

    private func playDone() {
        guard Preferences.playSound else { return }
        shredderSound?.stop()
        shredderSound?.play()
    }

    // MARK: - Acciones de menú

    @objc private func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Borrar"
        panel.message = "Elegí archivos o carpetas para borrar de forma segura."
        panel.begin { [weak self] result in
            if result == .OK { self?.incomingWhileRunning(panel.urls) }
        }
    }

    @objc private func openPreferences() { prefsWC.showWindow() }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Permanent Eraser",
            .applicationVersion: "3.0 (Apple Silicon)",
            .credits: NSAttributedString(string:
                "Reescritura nativa en Swift para Apple Silicon, basada en Permanent Eraser de Edenwaith (Chad Armstrong). Licencia MIT.")
        ])
    }

    // MARK: - Menú

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Acerca de Permanent Eraser", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Preferencias…", action: #selector(openPreferences), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ocultar Permanent Eraser", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Ocultar otras", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Mostrar todo", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Salir de Permanent Eraser", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "Archivo")
        fileItem.submenu = fileMenu
        fileMenu.addItem(withTitle: "Abrir…", action: #selector(openPanel), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Cerrar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Ventana")
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }
}
