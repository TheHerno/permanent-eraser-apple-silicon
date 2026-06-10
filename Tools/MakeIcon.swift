// Genera el ícono de la app (1024x1024 PNG) con tema de trituradora de papel.
// No forma parte de la app; se usa para producir Resources/PermanentEraser.icns.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let S = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8,
                    bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: a)
}
func rrect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
           cornerWidth: r, cornerHeight: r, transform: nil)
}

// Trabajar en coordenadas con el origen arriba-izquierda (como en pantalla).
ctx.translateBy(x: 0, y: CGFloat(S))
ctx.scaleBy(x: 1, y: -1)

// --- Fondo: rectángulo redondeado con degradado rojo ---
let bg = rrect(96, 96, 832, 832, 186)
ctx.saveGState()
ctx.addPath(bg); ctx.clip()
let grad = CGGradient(colorsSpace: cs,
                      colors: [rgb(240, 86, 78), rgb(166, 13, 20)] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 120, y: 120),
                       end: CGPoint(x: 904, y: 904), options: [])
ctx.restoreGState()

// --- Hoja de papel entrando a la trituradora ---
ctx.setFillColor(rgb(255, 255, 255))
ctx.addPath(rrect(362, 248, 300, 252, 14)); ctx.fillPath()

// Líneas de "texto" en el papel
ctx.setFillColor(rgb(208, 208, 212))
let lines: [(Double, Double)] = [(296, 240), (332, 240), (368, 200), (404, 240), (440, 150)]
for (y, w) in lines {
    ctx.addPath(rrect(392, y, w, 18, 9)); ctx.fillPath()
}

// --- Cuerpo de la trituradora ---
ctx.setFillColor(rgb(44, 44, 51))
ctx.addPath(rrect(288, 470, 448, 118, 28)); ctx.fillPath()
// Borde superior con brillo sutil
ctx.setFillColor(rgb(78, 78, 88))
ctx.addPath(rrect(288, 470, 448, 12, 8)); ctx.fillPath()
// Ranura de entrada (oscura)
ctx.setFillColor(rgb(16, 16, 20))
ctx.addPath(rrect(322, 502, 380, 20, 10)); ctx.fillPath()

// --- Tiras de papel trituradas saliendo por abajo ---
ctx.setFillColor(rgb(247, 247, 247))
let stripW = 28.0, gap = 14.0, startX = 372.0, topY = 588.0
let lengths = [120.0, 168.0, 96.0, 150.0, 110.0, 175.0, 130.0]
for (i, len) in lengths.enumerated() {
    let x = startX + Double(i) * (stripW + gap)
    ctx.addPath(rrect(x, topY, stripW, len, stripW / 2)); ctx.fillPath()
}

// --- Exportar PNG ---
let outURL = URL(fileURLWithPath: CommandLine.arguments.count > 1
                 ? CommandLine.arguments[1] : "icon_1024.png")
let image = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
if CGImageDestinationFinalize(dest) {
    print("Ícono escrito en \(outURL.path)")
} else {
    print("Error al escribir el PNG"); exit(1)
}
