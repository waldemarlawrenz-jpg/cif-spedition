// Zeichnet das App-Symbol „C.I.F“ (schwarz auf weiß) als 1024er PNG.
// Wird beim Bauen von DMG-erstellen.command aufgerufen: swift Resources/AppIcon.swift ziel.png
import AppKit

let groesse = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: groesse, pixelsHigh: groesse,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// weiße Kachel im macOS-Raster (824 × 824, abgerundet) mit leichtem Schatten
let kachel = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGraphicsContext.saveGraphicsState()
let schatten = NSShadow()
schatten.shadowColor = NSColor.black.withAlphaComponent(0.3)
schatten.shadowOffset = NSSize(width: 0, height: -12)
schatten.shadowBlurRadius = 28
schatten.set()
NSColor.white.setFill()
kachel.fill()
NSGraphicsContext.restoreGraphicsState()
NSColor.black.withAlphaComponent(0.1).setStroke()
kachel.lineWidth = 2
kachel.stroke()

// Schriftzug mittig
let schrift = NSFont(name: "Helvetica-Bold", size: 300) ?? NSFont.boldSystemFont(ofSize: 300)
let text = NSAttributedString(string: "C.I.F", attributes: [.font: schrift, .foregroundColor: NSColor.black])
let breite = text.size().width
let grundlinie = (CGFloat(groesse) - schrift.capHeight) / 2
text.draw(at: NSPoint(x: (CGFloat(groesse) - breite) / 2, y: grundlinie + schrift.descender))

NSGraphicsContext.restoreGraphicsState()
let daten = rep.representation(using: .png, properties: [:])!
try! daten.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
