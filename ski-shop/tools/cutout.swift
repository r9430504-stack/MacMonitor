// Вырезает фон с фото (встроенный в macOS Vision) и кладёт предмет на светлый фон.
// Запуск: swift tools/cutout.swift вход.jpg выход.png  (прозрачный фон)
import Foundation
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let src = CIImage(contentsOf: URL(fileURLWithPath: args[1]), options: [.applyOrientationProperty: true]) else {
    print("usage: cutout in.jpg out.jpg"); exit(1)
}
let req = VNGenerateForegroundInstanceMaskRequest()
let handler = VNImageRequestHandler(ciImage: src)
try handler.perform([req])
guard let obs = req.results?.first else { print("предмет не найден"); exit(2) }
let maskBuf = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
let mask = CIImage(cvPixelBuffer: maskBuf)
let bg = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: src.extent)
let blend = CIFilter.blendWithMask()
blend.inputImage = src; blend.backgroundImage = bg; blend.maskImage = mask
let ctx = CIContext()
guard let out = blend.outputImage, let cg = ctx.createCGImage(out, from: src.extent) else { exit(3) }
let rep = NSBitmapImageRep(cgImage: cg)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("ok", args[2])
