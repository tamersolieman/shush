// Draws Resources/AppIcon-source.png from the two tone mark: `swift Scripts/make-icon-source.swift`,
// then `make icon`.
import AppKit

let size = 1024
// Apple's icon grid leaves a margin around the tile.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)

guard let mark = NSImage(contentsOfFile: "Resources/Mark/mark-two-tone.svg"),
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
else { fatalError("run from the repository root") }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let corner = tile.width * 0.225
NSColor.white.setFill()
NSBezierPath(roundedRect: tile, xRadius: corner, yRadius: corner).fill()
NSColor(srgbRed: 0xC7 / 255, green: 0xD0 / 255, blue: 0xD6 / 255, alpha: 1).setStroke()
let edge = NSBezierPath(roundedRect: tile.insetBy(dx: 2, dy: 2), xRadius: corner - 2, yRadius: corner - 2)
edge.lineWidth = 4
edge.stroke()
let side = tile.width * 0.72
mark.draw(in: NSRect(x: (CGFloat(size) - side) / 2, y: (CGFloat(size) - side) / 2, width: side, height: side))
NSGraphicsContext.restoreGraphicsState()

try! bitmap.representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: "Resources/AppIcon-source.png"))
