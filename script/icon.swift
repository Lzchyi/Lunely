// A build-time renderer for the original vector mark. No UI or network access.
import AppKit

let root = URL(fileURLWithPath: ".build/Lunely.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
guard let artwork = NSImage(contentsOfFile: "Resources/Lunely.svg") else { fatalError("Missing icon") }
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let width = size * scale
        let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
        artwork.draw(in: NSRect(x: 0, y: 0, width: width, height: width))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let file = root.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try pixels.representation(using: .png, properties: [:])!.write(to: file)
    }
}
