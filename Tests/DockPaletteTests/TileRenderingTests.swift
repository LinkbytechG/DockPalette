import AppKit
import SwiftUI
import XCTest
import DockPaletteCore
@testable import DockPalette

final class TileRenderingTests: XCTestCase {
    func testRenderedIconAndIndicatorStayInsideCompactCellAtBothDotSizes() async throws {
        try await MainActor.run {
            for names in [false, true] {
                for dot in [4, 16] {
                    let metrics = PaletteLayout.metrics(iconSize: 58, showsAppNames: names, runningDotSize: dot)
                    let content = PaletteTileContent(name: "很长的应用名称 App", running: true, metrics: metrics) {
                        Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 1)
                    }
                    .paletteTheme(PaletteTheme(runningDotColor: .init(red: 0, green: 255, blue: 0), dotSize: dot))
                    .environment(\.colorScheme, .light)
                    let renderer = ImageRenderer(content: content)
                    renderer.scale = 1
                    let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
                    XCTAssertEqual(bitmap.pixelsWide, Int(metrics.tileWidth))
                    XCTAssertEqual(bitmap.pixelsHigh, Int(metrics.tileHeight))
                    var iconPixels: [CGPoint] = [], dotPixels: [CGPoint] = []
                    for y in 0..<bitmap.pixelsHigh {
                        for x in 0..<bitmap.pixelsWide {
                            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.9 else { continue }
                            // Allow color-profile conversion while separating the saturated fixtures from the shadow/text.
                            if color.redComponent > 0.8 && color.greenComponent < 0.3 && color.blueComponent < 0.3 {
                                iconPixels.append(CGPoint(x: x, y: y))
                            }
                            if color.greenComponent > 0.8 && color.redComponent < 0.3 && color.blueComponent < 0.3 {
                                dotPixels.append(CGPoint(x: x, y: y))
                            }
                        }
                    }
                    XCTAssertEqual(iconPixels.count, 58 * 58, "The icon must retain its requested size")
                    XCTAssertEqual(iconPixels.map(\.y).min(), 4)
                    XCTAssertEqual(iconPixels.map(\.x).min(), names ? 11 : 4)
                    let dotTop = try XCTUnwrap(dotPixels.map(\.y).min())
                    let dotBottom = try XCTUnwrap(dotPixels.map(\.y).max())
                    XCTAssertGreaterThan(dotTop, 61 + (names ? 16 : 0))
                    XCTAssertLessThan(dotBottom, CGFloat(bitmap.pixelsHigh - 2), "The dot must not reach the lower edge")
                }
            }
        }
    }
}
