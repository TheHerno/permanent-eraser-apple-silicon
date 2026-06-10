//
//  PreferencesWindowController.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//

import AppKit

final class PreferencesWindowController: NSObject {

    let window: NSWindow
    private let methodPopup = NSPopUpButton()
    private let methodDetail = NSTextField(labelWithString: "")
    private let warnCheck = NSButton(checkboxWithTitle: NSLocalizedString("Warn before erasing", comment: "Preferences checkbox"), target: nil, action: nil)
    private let soundCheck = NSButton(checkboxWithTitle: NSLocalizedString("Play sound when finished", comment: "Preferences checkbox"), target: nil, action: nil)
    private let ssdCheck = NSButton(checkboxWithTitle: NSLocalizedString("Optimize for SSD (1 pass)", comment: "Preferences checkbox"), target: nil, action: nil)

    override init() {
        let size = NSSize(width: 460, height: 250)
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.title = NSLocalizedString("Preferences", comment: "Preferences window title")
        window.isReleasedWhenClosed = false
        window.center()
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        window.contentView = content
        super.init()

        let methodLabel = NSTextField(labelWithString: NSLocalizedString("Erase method:", comment: "Preferences label"))
        methodLabel.frame = NSRect(x: 20, y: 200, width: 160, height: 20)
        methodLabel.alignment = .right
        content.addSubview(methodLabel)

        methodPopup.frame = NSRect(x: 190, y: 196, width: 250, height: 26)
        methodPopup.addItems(withTitles: EraseMethod.allCases.map { $0.displayName })
        if let idx = EraseMethod.allCases.firstIndex(of: Preferences.method) {
            methodPopup.selectItem(at: idx)
        }
        methodPopup.target = self
        methodPopup.action = #selector(methodChanged)
        content.addSubview(methodPopup)

        methodDetail.frame = NSRect(x: 190, y: 142, width: 250, height: 48)
        methodDetail.font = .systemFont(ofSize: 11)
        methodDetail.textColor = .secondaryLabelColor
        methodDetail.maximumNumberOfLines = 3
        methodDetail.lineBreakMode = .byWordWrapping
        content.addSubview(methodDetail)

        ssdCheck.frame = NSRect(x: 190, y: 116, width: 250, height: 20)
        ssdCheck.state = Preferences.optimizeForSSD ? .on : .off
        ssdCheck.target = self
        ssdCheck.action = #selector(ssdChanged)
        content.addSubview(ssdCheck)

        warnCheck.frame = NSRect(x: 190, y: 92, width: 250, height: 20)
        warnCheck.state = Preferences.warnBeforeErasing ? .on : .off
        warnCheck.target = self
        warnCheck.action = #selector(warnChanged)
        content.addSubview(warnCheck)

        soundCheck.frame = NSRect(x: 190, y: 68, width: 250, height: 20)
        soundCheck.state = Preferences.playSound ? .on : .off
        soundCheck.target = self
        soundCheck.action = #selector(soundChanged)
        content.addSubview(soundCheck)

        let note = NSTextField(wrappingLabelWithString:
            NSLocalizedString("With \u{201C}Optimize for SSD\u{201D} on, internal SSDs get 1 pass (extra passes add no security due to copy-on-write/wear-leveling and wear the disk). Turn it off to force all passes.", comment: "Preferences footnote"))
        note.frame = NSRect(x: 20, y: 10, width: size.width - 40, height: 48)
        note.font = .systemFont(ofSize: 10)
        note.textColor = .tertiaryLabelColor
        content.addSubview(note)

        updateDetail()
    }

    func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func updateDetail() {
        methodDetail.stringValue = Preferences.method.detail
    }

    @objc private func methodChanged() {
        let idx = methodPopup.indexOfSelectedItem
        if idx >= 0 && idx < EraseMethod.allCases.count {
            Preferences.method = EraseMethod.allCases[idx]
            updateDetail()
        }
    }
    @objc private func warnChanged() { Preferences.warnBeforeErasing = (warnCheck.state == .on) }
    @objc private func soundChanged() { Preferences.playSound = (soundCheck.state == .on) }
    @objc private func ssdChanged() { Preferences.optimizeForSSD = (ssdCheck.state == .on) }
}
