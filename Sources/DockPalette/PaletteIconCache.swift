import AppKit
import SwiftUI
import DockPaletteCore

@MainActor
final class PaletteIconAsset: ObservableObject {
    typealias Loader = @Sendable (LauncherItem, Int) -> CGImage?
    @Published private(set) var bitmap: CGImage?
    private(set) var requestedPixels = 0
    private var loadedPixels = 0
    /// The bundle's modification date when the current bitmap was read; detects in-place app updates.
    private var sourceStamp: Date?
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
            let stamp = Self.sourceStamp(for: item)
            let bitmap = autoreleasepool { loader(item, pixels) }
            guard work?.isCancelled == false else { return }
            Task { @MainActor [weak self] in
                guard let self, self.requestID == id else { return }
                // Retain a ready image while upgrading resolution, including failed upgrades.
                if let bitmap {
                    self.bitmap = bitmap
                    self.loadedPixels = pixels
                    self.sourceStamp = stamp
                } else {
                    self.requestedPixels = self.loadedPixels
                }
                self.operation = nil
            }
        }
        operation = work
        queue.addOperation(work)
    }

    /// Reloads in place, keeping the current bitmap visible until the new one is ready.
    func reloadIfSourceChanged(_ item: LauncherItem, queue: OperationQueue) -> Bool {
        guard loadedPixels > 0, Self.sourceStamp(for: item) != sourceStamp else { return false }
        let pixels = max(requestedPixels, loadedPixels)
        requestedPixels = 0
        prepare(item, pixels: pixels, queue: queue)
        return true
    }

    /// Updaters replace the bundle or at least its Info.plist; either changes one of these dates.
    nonisolated static func sourceStamp(for item: LauncherItem) -> Date? {
        let bundle = URL(fileURLWithPath: item.path)
        return [bundle, bundle.appendingPathComponent("Contents/Info.plist")].compactMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.max()
    }

    nonisolated fileprivate static func loadBitmap(_ item: LauncherItem, pixels: Int) -> CGImage? {
        let source = item.resolvedURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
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
                // Warm-up repeats on every running-app change; it must not make every icon "recently used".
                _ = self?.asset(for: item, size: size, priority: .low, touch: false)
                if index % 16 == 15 { await Task.yield() }
            }
        }
    }

    private static func key(_ item: LauncherItem) -> String { item.id + "|" + item.path }
    private static func pixels(_ size: CGFloat) -> Int { min(256, max(64, Int(ceil(size * 2)))) }

    func asset(for item: LauncherItem, size: CGFloat,
               priority: Operation.QueuePriority = .veryHigh, touch: Bool = true) -> PaletteIconAsset {
        let key = Self.key(item)
        // Prepare at 2x once, so dragging across Retina displays never decodes an icon mid-frame.
        let pixels = Self.pixels(size)
        if let asset = liveAssets[key]?.value {
            let previousPixels = asset.requestedPixels
            asset.prepare(item, pixels: pixels, queue: queue, priority: priority)
            if previousPixels != asset.requestedPixels, entries.object(forKey: key as NSString) != nil {
                entries.setObject(asset, forKey: key as NSString, cost: asset.requestedPixels * asset.requestedPixels * 4)
            }
            retain(asset, key: key, pixels: pixels, touch: touch)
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
        retain(asset, key: key, pixels: pixels, touch: touch)
        return asset
    }

    /// Returns whether the app changed on disk and its icon is being reloaded.
    @discardableResult
    func reloadIfSourceChanged(_ item: LauncherItem) -> Bool {
        let key = Self.key(item)
        guard let asset = liveAssets[key]?.value ?? retained[key]?.asset else { return false }
        return asset.reloadIfSourceChanged(item, queue: queue)
    }

    private func retain(_ asset: PaletteIconAsset, key: String, pixels: Int, touch: Bool) {
        guard catalog[key] != nil else { return }
        // Untouched warm-up entries rank below anything a page has shown, so they are evicted first.
        let stamp: UInt64
        if touch { access &+= 1; stamp = access } else { stamp = retained[key]?.access ?? 0 }
        let dimension = max(pixels, asset.bitmap?.width ?? 0, asset.requestedPixels)
        let cost = dimension * dimension * 4
        retainedCost += cost - (retained[key]?.cost ?? 0)
        retained[key] = RetainedAsset(asset: asset, cost: cost, access: stamp)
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
