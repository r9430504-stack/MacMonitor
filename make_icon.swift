import AppKit

// Рисуем иконку MacMonitor 1024×1024: глянцевый градиентный квадрат + монитор.
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let rgb = CGColorSpaceCreateDeviceRGB()

// Скруглённый квадрат с прозрачными полями (стиль macOS)
let margin = size * 0.085
let rect = CGRect(x: margin, y: margin, width: size - 2*margin, height: size - 2*margin)
let radius = rect.width * 0.2237
let round = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.addPath(round); ctx.clip()

// Градиент (сине → мятный → фиолетовый)
let grad = CGGradient(colorsSpace: rgb, colors: [
    NSColor(srgbRed: 0.24, green: 0.53, blue: 1.00, alpha: 1).cgColor,
    NSColor(srgbRed: 0.10, green: 0.78, blue: 0.74, alpha: 1).cgColor,
    NSColor(srgbRed: 0.48, green: 0.34, blue: 0.96, alpha: 1).cgColor
] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.maxY),
                       end: CGPoint(x: rect.maxX, y: rect.minY), options: [])

// Верхний глянцевый блик
let gloss = CGGradient(colorsSpace: rgb, colors: [
    NSColor.white.withAlphaComponent(0.30).cgColor,
    NSColor.white.withAlphaComponent(0.0).cgColor] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gloss, start: CGPoint(x: rect.midX, y: rect.maxY),
                       end: CGPoint(x: rect.midX, y: rect.midY + rect.height*0.08), options: [])
ctx.restoreGState()

// --- Монитор ---
let sw = rect.width * 0.54
let sh = sw * 0.60
let sx = rect.midX - sw/2
let sy = rect.midY - sh/2 + rect.height * 0.055
let screenRect = CGRect(x: sx, y: sy, width: sw, height: sh)
let sr = sw * 0.09

// Тень под монитором
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40,
              color: NSColor.black.withAlphaComponent(0.28).cgColor)
ctx.setFillColor(NSColor.white.cgColor)
ctx.addPath(CGPath(roundedRect: screenRect, cornerWidth: sr, cornerHeight: sr, transform: nil))
ctx.fillPath()
ctx.restoreGState()

// Тёмный «экран» внутри
let inner = screenRect.insetBy(dx: sw*0.055, dy: sw*0.055)
let innerPath = CGPath(roundedRect: inner, cornerWidth: sr*0.7, cornerHeight: sr*0.7, transform: nil)
ctx.addPath(innerPath); ctx.clip()
let screenGrad = CGGradient(colorsSpace: rgb, colors: [
    NSColor(srgbRed: 0.11, green: 0.16, blue: 0.34, alpha: 1).cgColor,
    NSColor(srgbRed: 0.06, green: 0.10, blue: 0.22, alpha: 1).cgColor] as CFArray, locations: [0,1])!
ctx.drawLinearGradient(screenGrad, start: CGPoint(x: inner.minX, y: inner.maxY),
                       end: CGPoint(x: inner.maxX, y: inner.minY), options: [])
// Диагональный блик на экране
ctx.setFillColor(NSColor.white.withAlphaComponent(0.10).cgColor)
let shine = CGMutablePath()
shine.move(to: CGPoint(x: inner.minX, y: inner.maxY))
shine.addLine(to: CGPoint(x: inner.minX + inner.width*0.42, y: inner.maxY))
shine.addLine(to: CGPoint(x: inner.minX, y: inner.maxY - inner.height*0.7))
shine.closeSubpath()
ctx.addPath(shine); ctx.fillPath()
ctx.resetClip()

// Ножка + подставка
ctx.setFillColor(NSColor.white.cgColor)
let neckTopW = sw*0.16, neckBotW = sw*0.30, neckH = rect.height*0.055
let neck = CGMutablePath()
neck.move(to: CGPoint(x: rect.midX - neckTopW/2, y: sy))
neck.addLine(to: CGPoint(x: rect.midX + neckTopW/2, y: sy))
neck.addLine(to: CGPoint(x: rect.midX + neckBotW/2, y: sy - neckH))
neck.addLine(to: CGPoint(x: rect.midX - neckBotW/2, y: sy - neckH))
neck.closeSubpath()
ctx.addPath(neck); ctx.fillPath()

let baseW = sw*0.52, baseH = rect.height*0.024
let baseRect = CGRect(x: rect.midX - baseW/2, y: sy - neckH - baseH, width: baseW, height: baseH)
ctx.addPath(CGPath(roundedRect: baseRect, cornerWidth: baseH/2, cornerHeight: baseH/2, transform: nil))
ctx.fillPath()

NSGraphicsContext.restoreGraphicsState()

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("icon written: \(out.path)")
