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
    let background = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 195, yRadius: 195)
    NSGradient(starting: NSColor(srgbRed: 0.13, green: 0.25, blue: 0.29, alpha: 1),
               ending: NSColor(srgbRed: 0.035, green: 0.09, blue: 0.13, alpha: 1))!.draw(in: background, angle: -70)
    for row in 0..<3 {
        for column in 0..<3 {
            let selected = row == 1 && column == 1
            let rect = NSRect(x: 246 + column * 188, y: 246 + row * 188, width: 156, height: 156)
            let path = NSBezierPath(roundedRect: rect, xRadius: 37, yRadius: 37)
            (selected ? NSColor(srgbRed: 0.35, green: 0.94, blue: 0.80, alpha: 1)
                      : NSColor(white: 0.97, alpha: 0.87)).setFill()
            path.fill()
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
