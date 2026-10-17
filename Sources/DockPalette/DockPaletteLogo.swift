import AppKit
import SwiftUI

/// The logo drawn like the app icon (scripts/GenerateIcon.swift): three teal tones and one orange square
/// on a dark tile. It keeps its own colors and does not follow the theme accent.
enum DockPaletteMark {
    static let background = 0x14232B
    /// Top row first.
    static let tiles = [[0x4FC3BE, 0x2B6F73, 0x1F4A50], [0x2B6F73, 0x4FC3BE, 0x2B6F73], [0x1F4A50, 0x2B6F73, 0xD9822B]]
    /// Menu bar icons are monochrome templates, so the tones become opacities and the orange square stays solid.
    static let templateAlphas: [[CGFloat]] = [[1, 0.6, 0.35], [0.6, 1, 0.6], [0.35, 0.6, 1]]

    static func color(_ hex: Int) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: 1)
    }

    static func menuBarImage(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let tile = rect.width * 0.25, gap = rect.width * 0.08, origin = (rect.width - 3 * tile - 2 * gap) / 2
            for (row, alphas) in templateAlphas.enumerated() {
                for (column, alpha) in alphas.enumerated() {
                    NSColor.black.withAlphaComponent(alpha).setFill()
                    let square = NSRect(x: origin + CGFloat(column) * (tile + gap), y: origin + CGFloat(row) * (tile + gap),
                                        width: tile, height: tile)
                    NSBezierPath(roundedRect: square, xRadius: tile / 4, yRadius: tile / 4).fill()
                }
            }
            return true
        }
        image.isTemplate = true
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
