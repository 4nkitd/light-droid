import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let cs = CGColorSpaceCreateDeviceRGB()
let inset: CGFloat = 60
let rect = CGRect(x: inset, y: inset, width: 1024 - 2 * inset, height: 1024 - 2 * inset)
ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 190, cornerHeight: 190, transform: nil))
ctx.clip()
let colors = [CGColor(red: 0.16, green: 0.27, blue: 0.66, alpha: 1), CGColor(red: 0.05, green: 0.08, blue: 0.24, alpha: 1)] as CFArray
let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 1024 - inset), end: CGPoint(x: 512, y: inset), options: [])

// phone body
let phone = CGRect(x: 512 - 176, y: 512 - 306, width: 352, height: 612)
ctx.addPath(CGPath(roundedRect: phone, cornerWidth: 78, cornerHeight: 78, transform: nil))
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.fillPath()
// screen
let scr = phone.insetBy(dx: 20, dy: 20)
ctx.addPath(CGPath(roundedRect: scr, cornerWidth: 60, cornerHeight: 60, transform: nil))
let sc = [CGColor(red: 0.35, green: 0.58, blue: 1, alpha: 1), CGColor(red: 0.10, green: 0.32, blue: 0.92, alpha: 1)] as CFArray
ctx.saveGState()
ctx.clip()
ctx.drawLinearGradient(CGGradient(colorsSpace: cs, colors: sc, locations: [0, 1])!, start: CGPoint(x: 512, y: scr.maxY), end: CGPoint(x: 512, y: scr.minY), options: [])
ctx.restoreGState()
// white "play" triangle pointing right
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.move(to: CGPoint(x: 470, y: 570))
ctx.addLine(to: CGPoint(x: 470, y: 454))
ctx.addLine(to: CGPoint(x: 576, y: 512))
ctx.closePath()
ctx.fillPath()
// home indicator bar
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.85))
ctx.addPath(CGPath(roundedRect: CGRect(x: 512 - 56, y: scr.minY + 36, width: 112, height: 12), cornerWidth: 6, cornerHeight: 6, transform: nil))
ctx.fillPath()

NSGraphicsContext.restoreGraphicsState()
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
