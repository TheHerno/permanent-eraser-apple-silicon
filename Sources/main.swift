//
//  main.swift
//  Permanent Eraser (reescritura nativa Apple Silicon)
//

import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
