import AppKit
import SwiftUI

/// The logo drawn like the app icon (scripts/GenerateIcon.swift): three teal tones and one orange square
/// on a dark tile. It keeps its own colors and does not follow the theme accent.
enum DockPaletteMark {
    static let background = 0x14232B
    /// Top row first.
    static let tiles = [[0x4FC3BE, 0x2B6F73, 0x1F4A50], [0x2B6F73, 0x4FC3BE, 0x2B6F73], [0x1F4A50, 0x2B6F73, 0xD9822B]]

    static func color(_ hex: Int) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: 1)
    }

    static func nsColor(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// The full-color logo for the menu bar, with the app icon's proportions. Not a template,
    /// so it keeps its colors on light and dark menu bars like the app icon.
    static func menuBarImage(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let scale = rect.width / 864
            nsColor(background).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 195 * scale, yRadius: 195 * scale).fill()
            let tile = 172 * scale, gap = 52 * scale, origin = (rect.width - 3 * tile - 2 * gap) / 2
            for (row, colors) in tiles.enumerated() {
                for (column, hex) in colors.enumerated() {
                    nsColor(hex).setFill()
                    let square = NSRect(x: origin + CGFloat(column) * (tile + gap), y: origin + CGFloat(row) * (tile + gap),
                                        width: tile, height: tile)
                    NSBezierPath(roundedRect: square, xRadius: tile / 4, yRadius: tile / 4).fill()
                }
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "DockPalette"
        return image
    }
}

struct DockPaletteLogo: View {
    var size: CGFloat

    var body: some View {
        // Proportions of the 864-point tile in the app icon.
        let tile = size * 172 / 864, gap = size * 52 / 864
        VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { column in
                        RoundedRectangle(cornerRadius: tile / 4, style: .continuous)
                            .fill(DockPaletteMark.color(DockPaletteMark.tiles[row][column]))
                            .frame(width: tile, height: tile)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .background(DockPaletteMark.color(DockPaletteMark.background),
                    in: RoundedRectangle(cornerRadius: size * 195 / 864, style: .continuous))
        .accessibilityHidden(true)
    }
}
