#!/usr/bin/env swift
// Renders the app icon at every required size and packs it into Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift
import AppKit

let canvas: CGFloat = 1024

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
}

func withShadow(_ blur: CGFloat, _ dy: CGFloat, _ alpha: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowBlurRadius = blur
    s.shadowOffset = NSSize(width: 0, height: dy)
    s.shadowColor = NSColor.black.withAlphaComponent(alpha)
    s.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

func drawTile(_ r: CGRect, top: UInt32, bottom: UInt32) {
    let path = rounded(r, 22)
    NSGradient(starting: color(top), ending: color(bottom))!.draw(in: path, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    color(0x000000, 0.14).setFill()
    CGRect(x: r.minX, y: r.maxY - 38, width: r.width, height: 38).fill()
    NSGraphicsContext.restoreGraphicsState()
    for i in 0 ..< 3 {
        color(0xFFFFFF, 0.92).setFill()
        NSBezierPath(ovalIn: CGRect(x: r.minX + 16 + CGFloat(i) * 22, y: r.maxY - 26, width: 13, height: 13)).fill()
    }
}

func drawIcon() {
    // Squircle body (macOS icon grid: 824pt body inside a 1024pt canvas).
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = rounded(body, 185)
    withShadow(28, -12, 0.3) {
        color(0x3B2C9E).setFill()
        bodyPath.fill()
    }
    NSGradient(colors: [color(0x7B8BFF), color(0x5A55E6), color(0x3A2A9C)])!.draw(in: bodyPath, angle: -60)

    // Soft highlight along the top.
    NSGraphicsContext.saveGraphicsState()
    bodyPath.addClip()
    NSGradient(starting: color(0xFFFFFF, 0.18), ending: color(0xFFFFFF, 0))!
        .draw(in: CGRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Two desktops stacked behind the front one.
    let size = CGSize(width: 600, height: 430)
    rounded(CGRect(origin: CGPoint(x: 264, y: 345), size: size), 48).fill(with: color(0xFFFFFF, 0.22))
    rounded(CGRect(origin: CGPoint(x: 222, y: 295), size: size), 48).fill(with: color(0xFFFFFF, 0.42))

    // Front desktop with an arranged set of windows.
    let front = CGRect(origin: CGPoint(x: 180, y: 245), size: size)
    withShadow(30, -14, 0.35) {
        rounded(front, 48).fill(with: color(0xF7F8FF))
    }
    drawTile(CGRect(x: 210, y: 275, width: 300, height: 370), top: 0xFF8A65, bottom: 0xF2545B)
    drawTile(CGRect(x: 532, y: 470, width: 218, height: 175), top: 0xFFD54F, bottom: 0xFFA726)
    drawTile(CGRect(x: 532, y: 275, width: 218, height: 173), top: 0x5EEAD4, bottom: 0x14B8A6)
}

extension NSBezierPath {
    func fill(with c: NSColor) { c.setFill(); fill() }
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / canvas
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    try! png(pixels: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(pixels: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! png(pixels: 1024).write(to: root.appendingPathComponent("Resources/AppIcon.png"))

let out = root.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try! p.run()
p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
