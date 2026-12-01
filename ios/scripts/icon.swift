// Draws the app icon: a two-tone capsule and a 'taken' check mark on a night gradient.
//   swift scripts/icon.swift Meds/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import AppKit

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r/255, green: g/255, blue: b/255, alpha: a) }
let rgb = CGColorSpaceCreateDeviceRGB()

// Background: deep indigo → violet, with a soft glow top-left.
let bg = CGGradient(colorsSpace: rgb, colors: [c(36, 30, 92), c(92, 64, 200)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: S), end: CGPoint(x: S, y: 0), options: [])
let glow = CGGradient(colorsSpace: rgb, colors: [c(140, 160, 255, 0.45), c(140, 160, 255, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 300, y: 760), startRadius: 0, endCenter: CGPoint(x: 300, y: 760), endRadius: 560, options: [])

// Capsule, tilted 45°.
ctx.saveGState()
ctx.translateBy(x: 470, y: 560)
ctx.rotate(by: .pi / 4)
let w: CGFloat = 640, h: CGFloat = 250
let capsule = CGPath(roundedRect: CGRect(x: -w/2, y: -h/2, width: w, height: h), cornerWidth: h/2, cornerHeight: h/2, transform: nil)
ctx.setShadow(offset: CGSize(width: 0, height: -24), blur: 50, color: c(10, 5, 40, 0.55))
ctx.addPath(capsule); ctx.setFillColor(c(255, 255, 255)); ctx.fillPath()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
// Left half: warm coral gradient.
ctx.saveGState()
ctx.addPath(capsule); ctx.clip()
ctx.clip(to: CGRect(x: -w/2, y: -h/2, width: w/2, height: h))
let coral = CGGradient(colorsSpace: rgb, colors: [c(255, 150, 110), c(255, 86, 120)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(coral, start: CGPoint(x: 0, y: h/2), end: CGPoint(x: 0, y: -h/2), options: [])
ctx.restoreGState()
// Right half: subtle shading on white.
ctx.saveGState()
ctx.addPath(capsule); ctx.clip()
ctx.clip(to: CGRect(x: 0, y: -h/2, width: w/2, height: h))
let white = CGGradient(colorsSpace: rgb, colors: [c(255, 255, 255), c(222, 226, 245)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(white, start: CGPoint(x: 0, y: h/2), end: CGPoint(x: 0, y: -h/2), options: [])
ctx.restoreGState()
// Highlight stripe.
let hl = CGPath(roundedRect: CGRect(x: -w/2 + 60, y: h/2 - 78, width: w - 120, height: 34), cornerWidth: 17, cornerHeight: 17, transform: nil)
ctx.addPath(hl); ctx.setFillColor(c(255, 255, 255, 0.45)); ctx.fillPath()
// Seam.
ctx.setFillColor(c(60, 40, 120, 0.18)); ctx.fill(CGRect(x: -4, y: -h/2, width: 8, height: h))
ctx.restoreGState()

// Check mark badge, bottom right: "taken".
ctx.saveGState()
let center = CGPoint(x: 752, y: 268)
let r: CGFloat = 150
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: c(10, 5, 40, 0.5))
ctx.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
ctx.setFillColor(c(255, 255, 255)); ctx.fillPath()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
let ri = r - 22
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: center.x - ri, y: center.y - ri, width: 2 * ri, height: 2 * ri))
ctx.clip()
let green = CGGradient(colorsSpace: rgb, colors: [c(90, 220, 130), c(36, 170, 90)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(green, start: CGPoint(x: center.x, y: center.y + ri), end: CGPoint(x: center.x, y: center.y - ri), options: [])
ctx.restoreGState()
let check = CGMutablePath()
check.move(to: CGPoint(x: center.x - 62, y: center.y + 2))
check.addLine(to: CGPoint(x: center.x - 18, y: center.y - 44))
check.addLine(to: CGPoint(x: center.x + 66, y: center.y + 52))
ctx.addPath(check)
ctx.setStrokeColor(c(255, 255, 255)); ctx.setLineWidth(34); ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.strokePath()
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
