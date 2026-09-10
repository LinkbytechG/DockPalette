import AppKit
import SwiftUI
import DockPaletteCore

@MainActor
final class PaletteIconAsset: ObservableObject {
    @Published private(set) var bitmap: CGImage?
    private(set) var requestedPixels = 0
    private var operation: Operation?

    func prepare(_ item: LauncherItem, pixels: Int, queue: OperationQueue) {
        guard pixels > requestedPixels else { return }
        requestedPixels = pixels
        operation?.cancel()
        let work = BlockOperation()
        work.addExecutionBlock { [weak self, weak work] in
            guard work?.isCancelled == false else { return }
            let bitmap = autoreleasepool { Self.loadBitmap(item, pixels: pixels) }
            guard work?.isCancelled == false else { return }
            Task { @MainActor [weak self] in
                guard let self, self.requestedPixels == pixels else { return }
                self.bitmap = bitmap
                self.operation = nil
            }
        }
        operation = work
        queue.addOperation(work)
    }

    nonisolated private static func loadBitmap(_ item: LauncherItem, pixels: Int) -> CGImage? {
        let url = FileManager.default.fileExists(atPath: item.path) ? URL(fileURLWithPath: item.path)
            : item.bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        let source = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(named: NSImage.applicationIconName)
        guard let image = source?.copy() as? NSImage,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero,
                   operation: .copy, fraction: 1, respectFlipped: false, hints: nil)
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }
}

@MainActor
final class PaletteIconCache {
    private let entries = NSCache<NSString, PaletteIconAsset>()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "DockPalette icon preparation"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    init() { entries.countLimit = 256; entries.totalCostLimit = 48 * 1024 * 1024 }

    func asset(for item: LauncherItem, size: CGFloat) -> PaletteIconAsset {
        let key = (item.id + "|" + item.path) as NSString
        // Prepare at 2x once, so dragging across Retina displays never decodes an icon mid-frame.
        let pixels = min(256, max(64, Int(ceil(size * 2))))
        let asset = entries.object(forKey: key) ?? PaletteIconAsset()
        asset.prepare(item, pixels: pixels, queue: queue)
        entries.setObject(asset, forKey: key, cost: asset.requestedPixels * asset.requestedPixels * 4)
        return asset
    }
}

struct PreparedPaletteIcon: View {
    @ObservedObject var asset: PaletteIconAsset
    var body: some View {
        Group {
            if let bitmap = asset.bitmap {
                Image(decorative: bitmap, scale: 2).resizable().interpolation(.high)
            } else {
                Image(systemName: "app.dashed").resizable().scaledToFit().padding(8).foregroundStyle(.tertiary)
            }
        }
        .transaction { $0.animation = nil }
    }
}
