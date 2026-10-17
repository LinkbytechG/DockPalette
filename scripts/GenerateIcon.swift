import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = output.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(size: Int) -> Data {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let scale = CGFloat(size) / 1024
    let transform = AffineTransform(scale: scale)
    (transform as NSAffineTransform).concat()
    func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    color(0x14232B).setFill()
    NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 195, yRadius: 195).fill()
    // Three teal tones and one orange accent, top row first, as on the 0.6.0 planning deck.
    let bright = 0x4FC3BE, middle = 0x2B6F73, dark = 0x1F4A50, accent = 0xD9822B
    let tones = [[bright, middle, dark], [middle, bright, middle], [dark, middle, accent]]
    let tile: CGFloat = 172, gap: CGFloat = 52, origin = (1024 - 3 * tile - 2 * gap) / 2
    for (row, colors) in tones.enumerated() {
        for (column, hex) in colors.enumerated() {
            // AppKit's origin is bottom-left, so the top row sits highest.
            let rect = NSRect(x: origin + CGFloat(column) * (tile + gap), y: origin + CGFloat(2 - row) * (tile + gap),
                              width: tile, height: tile)
            color(hex).setFill()
            NSBezierPath(roundedRect: rect, xRadius: tile / 4, yRadius: tile / 4).fill()
        }
    }
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
