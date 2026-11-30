import AppKit

let canvas = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
    let tile = NSBezierPath(roundedRect: NSRect(x: 106, y: 106, width: 812, height: 812), xRadius: 181, yRadius: 181)
    NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.17, blue: 0.24, alpha: 1),
               ending: NSColor(srgbRed: 0.08, green: 0.08, blue: 0.12, alpha: 1))?.draw(in: tile, angle: -70)
    NSColor.white.withAlphaComponent(0.16).setStroke()
    tile.lineWidth = 5
    tile.stroke()

    let back = NSBezierPath(roundedRect: NSRect(x: 420, y: 419, width: 296, height: 296), xRadius: 74, yRadius: 74)
    NSColor(srgbRed: 1, green: 0.70, blue: 0.58, alpha: 0.6).setStroke()
    back.lineWidth = 30
    back.stroke()

    let rect = NSRect(x: 304, y: 300, width: 306, height: 306)
    let front = NSBezierPath(roundedRect: rect, xRadius: 76, yRadius: 76)
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.81, blue: 0.72, alpha: 1),
               ending: NSColor(srgbRed: 1, green: 0.61, blue: 0.46, alpha: 1))?.draw(in: front, angle: -67)
    let ink = NSColor(srgbRed: 0.23, green: 0.14, blue: 0.18, alpha: 0.82)
    ink.setFill()
    NSBezierPath(roundedRect: NSRect(x: 369, y: 474, width: 176, height: 18), xRadius: 9, yRadius: 9).fill()
    NSBezierPath(roundedRect: NSRect(x: 369, y: 417, width: 112, height: 18), xRadius: 9, yRadius: 9).fill()
    return true
}
var rect = NSRect(origin: .zero, size: canvas.size)
let cgImage = canvas.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
