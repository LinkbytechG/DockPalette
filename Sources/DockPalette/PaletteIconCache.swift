import AppKit
import SwiftUI
import DockPaletteCore

@MainActor
final class PaletteIconAsset: ObservableObject {
    typealias Loader = @Sendable (LauncherItem, Int) -> CGImage?
    @Published private(set) var bitmap: CGImage?
    private(set) var requestedPixels = 0
    private var loadedPixels = 0
    private var operation: Operation?
    private var requestID = UUID()
    private let loader: Loader

    init(loader: @escaping Loader = { PaletteIconAsset.loadBitmap($0, pixels: $1) }) { self.loader = loader }
    deinit { operation?.cancel() }

    func prepare(_ item: LauncherItem, pixels: Int, queue: OperationQueue,
                 priority: Operation.QueuePriority = .veryHigh) {
        // A visible page can overtake catalog warm-up work that has not started yet.
        if let operation, priority.rawValue > operation.queuePriority.rawValue { operation.queuePriority = priority }
        guard pixels > requestedPixels else { return }
        requestedPixels = pixels
        operation?.cancel()
        let id = UUID()
        requestID = id
        let loader = loader
        let work = BlockOperation()
        work.queuePriority = priority
        work.addExecutionBlock { [weak self, weak work] in
            guard work?.isCancelled == false else { return }
            let bitmap = autoreleasepool { loader(item, pixels) }
            guard work?.isCancelled == false else { return }
            Task { @MainActor [weak self] in
                guard let self, self.requestID == id else { return }
                // Retain a ready image while upgrading resolution, including failed upgrades.
                if let bitmap {
                    self.bitmap = bitmap
                    self.loadedPixels = pixels
                } else {
                    self.requestedPixels = self.loadedPixels
                }
                self.operation = nil
            }
        }
        operation = work
        queue.addOperation(work)
    }

    nonisolated fileprivate static func loadBitmap(_ item: LauncherItem, pixels: Int) -> CGImage? {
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
    private struct WeakAsset { weak var value: PaletteIconAsset? }
    private struct RetainedAsset {
        let asset: PaletteIconAsset
        var cost: Int
        var access: UInt64
    }
    private let entries: NSCache<NSString, PaletteIconAsset>
    // NSCache may evict a mounted tile's entry. Its view still owns the asset, so find that same
    // object again instead of replacing its ready bitmap with an empty placeholder on hover.
    private var liveAssets: [String: WeakAsset] = [:]
    // Page and tab views are disposable. Keep the active catalog's decoded images alive
    // independently, with an explicit byte budget instead of NSCache's eviction heuristics.
    private var catalog: [String: LauncherItem] = [:]
    private var retained: [String: RetainedAsset] = [:]
    private(set) var retainedCost = 0
    private let retentionLimit: Int
    private var access: UInt64 = 0
    private var catalogPixels = 0
    private var warmup: Task<Void, Never>?
    private var insertionsSinceSweep = 0
    private let loader: PaletteIconAsset.Loader
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "DockPalette icon preparation"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    init(entries: NSCache<NSString, PaletteIconAsset> = NSCache(),
         retentionLimit: Int = 128 * 1024 * 1024,
         loader: @escaping PaletteIconAsset.Loader = { PaletteIconAsset.loadBitmap($0, pixels: $1) }) {
        self.entries = entries
        self.retentionLimit = max(0, retentionLimit)
        self.loader = loader
        entries.countLimit = 256
        entries.totalCostLimit = 48 * 1024 * 1024
    }

    deinit { warmup?.cancel() }

    func prepareCatalog(_ items: [LauncherItem], size: CGFloat) {
        let next = Dictionary(items.map { (Self.key($0), $0) }, uniquingKeysWith: { first, _ in first })
        let pixels = Self.pixels(size)
        guard catalog != next || catalogPixels != pixels else { return }
        warmup?.cancel()
        for key in catalog.keys where next[key] == nil {
            if let removed = retained.removeValue(forKey: key) { retainedCost -= removed.cost }
            entries.removeObject(forKey: key as NSString)
        }
        catalog = next
        catalogPixels = pixels
        // Large catalogs remain bounded. Visible/adjacent pages request the rest on demand.
        let count = retentionLimit / (pixels * pixels * 4)
        var seen = Set<String>()
        let candidates = items.filter { seen.insert(Self.key($0)).inserted }.prefix(count)
        warmup = Task { @MainActor [weak self] in
            for (index, item) in candidates.enumerated() {
                guard !Task.isCancelled else { return }
                _ = self?.asset(for: item, size: size, priority: .low)
                if index % 16 == 15 { await Task.yield() }
            }
        }
    }

    private static func key(_ item: LauncherItem) -> String { item.id + "|" + item.path }
    private static func pixels(_ size: CGFloat) -> Int { min(256, max(64, Int(ceil(size * 2)))) }

    func asset(for item: LauncherItem, size: CGFloat,
               priority: Operation.QueuePriority = .veryHigh) -> PaletteIconAsset {
        let key = item.id + "|" + item.path
        // Prepare at 2x once, so dragging across Retina displays never decodes an icon mid-frame.
        let pixels = Self.pixels(size)
        if let asset = liveAssets[key]?.value {
            let previousPixels = asset.requestedPixels
            asset.prepare(item, pixels: pixels, queue: queue, priority: priority)
            if previousPixels != asset.requestedPixels, entries.object(forKey: key as NSString) != nil {
                entries.setObject(asset, forKey: key as NSString, cost: asset.requestedPixels * asset.requestedPixels * 4)
            }
            retain(asset, key: key, pixels: pixels)
            return asset
        }
        insertionsSinceSweep += 1
        if insertionsSinceSweep >= 64 {
            liveAssets = liveAssets.filter { $0.value.value != nil }
            insertionsSinceSweep = 0
        }
        let asset = PaletteIconAsset(loader: loader)
        liveAssets[key] = WeakAsset(value: asset)
        asset.prepare(item, pixels: pixels, queue: queue, priority: priority)
        entries.setObject(asset, forKey: key as NSString, cost: asset.requestedPixels * asset.requestedPixels * 4)
        retain(asset, key: key, pixels: pixels)
        return asset
    }

    private func retain(_ asset: PaletteIconAsset, key: String, pixels: Int) {
        guard catalog[key] != nil else { return }
        access &+= 1
        let dimension = max(pixels, asset.bitmap?.width ?? 0, asset.requestedPixels)
        let cost = dimension * dimension * 4
        retainedCost += cost - (retained[key]?.cost ?? 0)
        retained[key] = RetainedAsset(asset: asset, cost: cost, access: access)
        while retainedCost > retentionLimit, let oldest = retained.min(by: { $0.value.access < $1.value.access }) {
            retained.removeValue(forKey: oldest.key)
            retainedCost -= oldest.value.cost
        }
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
