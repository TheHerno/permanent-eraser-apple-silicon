//
//  MainWindowController.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//
//  Ventana única con tres estados: inactivo (zona de arrastre), borrando
//  (icono + barra + cancelar) y finalizado (resumen). Acepta arrastres en
//  cualquier estado, además del arrastre sobre el icono del Dock.
//

import AppKit

/// Vista de contenido que acepta archivos arrastrados.
final class DropView: NSView {
    var onDrop: (([URL]) -> Void)?
    var highlighted = false { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) no soportado") }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        highlighted = true
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { highlighted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = sender.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: options) as? [URL],
              !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard highlighted else { return }
        let inset = bounds.insetBy(dx: 8, dy: 8)
        let path = NSBezierPath(roundedRect: inset, xRadius: 10, yRadius: 10)
        NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
        path.fill()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = 2
        path.setLineDash([6, 4], count: 2, phase: 0)
        path.stroke()
    }
}

final class MainWindowController: NSObject, NSWindowDelegate {

    enum State { case idle, erasing, done }

    let window: NSWindow
    private let dropView: DropView
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let progressBar = NSProgressIndicator()
    private let statusLabel = NSTextField(labelWithString: "")
    private let openButton = NSButton()
    private let cancelButton = NSButton()

    var onFilesDropped: (([URL]) -> Void)?
    var onOpen: (() -> Void)?
    var onCancel: (() -> Void)?

    private var appIcon: NSImage? { NSApp.applicationIconImage }

    override init() {
        let size = NSSize(width: 470, height: 250)
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = "Permanent Eraser"
        window.isReleasedWhenClosed = false
        window.center()

        dropView = DropView(frame: NSRect(origin: .zero, size: size))
        super.init()

        window.delegate = self
        window.contentView = dropView
        dropView.onDrop = { [weak self] urls in self?.onFilesDropped?(urls) }

        let H = size.height

        iconView.frame = NSRect(x: (size.width - 76) / 2, y: H - 22 - 76, width: 76, height: 76)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        dropView.addSubview(iconView)

        configure(titleLabel, size: 15, bold: true, frame: NSRect(x: 20, y: 128, width: size.width - 40, height: 22))
        configure(detailLabel, size: 12, bold: false, frame: NSRect(x: 30, y: 84, width: size.width - 60, height: 38))
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.maximumNumberOfLines = 2
        detailLabel.lineBreakMode = .byTruncatingMiddle
        configure(statusLabel, size: 11, bold: false, frame: NSRect(x: 20, y: 40, width: size.width - 40, height: 16))
        statusLabel.textColor = .tertiaryLabelColor

        progressBar.frame = NSRect(x: 40, y: 62, width: size.width - 80, height: 18)
        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        dropView.addSubview(progressBar)

        openButton.frame = NSRect(x: (size.width - 130) / 2, y: 14, width: 130, height: 30)
        openButton.bezelStyle = .rounded
        openButton.title = NSLocalizedString("Choose Files…", comment: "Open panel button")
        openButton.target = self
        openButton.action = #selector(openClicked)
        dropView.addSubview(openButton)

        cancelButton.frame = NSRect(x: (size.width - 110) / 2, y: 14, width: 110, height: 30)
        cancelButton.bezelStyle = .rounded
        cancelButton.title = NSLocalizedString("Cancel", comment: "Cancel button")
        cancelButton.keyEquivalent = "\u{1b}" // Esc
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        dropView.addSubview(cancelButton)

        apply(.idle)
    }

    private func configure(_ label: NSTextField, size: CGFloat, bold: Bool, frame: NSRect) {
        label.frame = frame
        label.alignment = .center
        label.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        label.isBezeled = false
        label.isEditable = false
        label.drawsBackground = false
        dropView.addSubview(label)
    }

    func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Estados

    func apply(_ state: State) {
        switch state {
        case .idle:
            iconView.image = appIcon
            titleLabel.stringValue = "Permanent Eraser"
            detailLabel.stringValue = NSLocalizedString("Drag files or folders here, or onto the Dock icon, to erase them securely.", comment: "Idle state hint")
            progressBar.isHidden = true
            progressBar.stopAnimation(nil)
            statusLabel.isHidden = true
            openButton.isHidden = false
            cancelButton.isHidden = true
        case .erasing:
            iconView.image = appIcon
            titleLabel.stringValue = NSLocalizedString("Preparing…", comment: "Progress state")
            detailLabel.stringValue = ""
            progressBar.isHidden = false
            progressBar.isIndeterminate = true
            progressBar.startAnimation(nil)
            statusLabel.isHidden = false
            statusLabel.stringValue = ""
            openButton.isHidden = true
            cancelButton.isHidden = false
            cancelButton.isEnabled = true
        case .done:
            iconView.image = appIcon
            progressBar.isHidden = true
            progressBar.stopAnimation(nil)
            statusLabel.isHidden = true
            openButton.isHidden = false
            cancelButton.isHidden = true
        }
    }

    func update(_ p: SecureEraser.Progress) {
        if progressBar.isIndeterminate {
            progressBar.isIndeterminate = false
            progressBar.stopAnimation(nil)
        }
        titleLabel.stringValue = NSLocalizedString("Erasing…", comment: "Progress state")
        detailLabel.stringValue = p.currentItem
        progressBar.doubleValue = p.fraction
        if p.itemsTotal > 1 {
            statusLabel.stringValue = String(format: NSLocalizedString("%d of %d", comment: "Progress counter"), min(p.itemsDone + 1, p.itemsTotal), p.itemsTotal)
        } else {
            statusLabel.stringValue = ""
        }
    }

    func showResult(title: String, detail: String) {
        apply(.done)
        titleLabel.stringValue = title
        detailLabel.stringValue = detail
    }

    func disableCancel() { cancelButton.isEnabled = false }

    // MARK: - Acciones

    @objc private func openClicked() { onOpen?() }
    @objc private func cancelClicked() {
        cancelButton.isEnabled = false
        titleLabel.stringValue = NSLocalizedString("Canceling…", comment: "Progress state")
        onCancel?()
    }
}
