// Disegna l'icona dell'app: una forma d'onda che diventa righe di testo.
// Uso: swift scripts/make-icon.swift <file.png>   (1024×1024)

import AppKit

let side = 1024
guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Uso: make-icon.swift <file.png>\n".utf8))
    exit(1)
}

let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: side,
    pixelsHigh: side,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext

func color(_ hex: UInt32) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

let paper = color(0xF4F0E7)
let ink = color(0x1E1E20)
let signal = color(0xE2472B)

// Fondo: il quadrato arrotondato della griglia delle icone di macOS.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.28))
context.addPath(tilePath)
context.setFillColor(paper)
context.fillPath()
context.restoreGState()

let thickness: CGFloat = 50
let centerY: CGFloat = 512

func pill(_ rect: CGRect, _ fill: CGColor) {
    let radius = min(rect.width, rect.height) / 2
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.setFillColor(fill)
    context.fillPath()
}

// A sinistra la voce: quattro barre verticali.
let barHeights: [CGFloat] = [150, 330, 440, 240]
let barGap: CGFloat = 36
let lineLength: CGFloat = 230
let middleGap: CGFloat = 62
let waveWidth = CGFloat(barHeights.count) * thickness + CGFloat(barHeights.count - 1) * barGap
var x = CGFloat(side) / 2 - (waveWidth + middleGap + lineLength) / 2

for height in barHeights {
    pill(CGRect(x: x, y: centerY - height / 2, width: thickness, height: height), signal)
    x += thickness + barGap
}

// A destra il testo: tre righe, l'ultima più corta.
x += middleGap - barGap
let lineSpacing: CGFloat = 96
for (index, length) in [lineLength, lineLength, lineLength * 0.6].enumerated() {
    let y = centerY + lineSpacing - CGFloat(index) * lineSpacing - thickness / 2
    pill(CGRect(x: x, y: y, width: length, height: thickness), ink)
}

try bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
