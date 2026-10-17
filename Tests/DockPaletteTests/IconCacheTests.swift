import AppKit
import Combine
import SwiftUI
import XCTest
import DockPaletteCore
@testable import DockPalette

final class IconCacheTests: XCTestCase {
    private struct GridSnapshot: View {
        let items: [LauncherItem]
        let metrics: PaletteLayout.GridMetrics
        let cache: PaletteIconCache
        let interaction: PaletteInteraction
        var selectedID: String?
        var translation: CGFloat = 0

        var body: some View {
            PalettePageGrid(items: items, metrics: metrics, selectedID: selectedID, runningIDs: [],
                            iconCache: cache, interaction: interaction, region: .primary, topInset: 12, theme: PaletteTheme())
                .equatable()
                .frame(width: metrics.gridWidth, height: metrics.contentHeight(itemCount: items.count) + 12, alignment: .top)
                .offset(x: translation).clipped()
                .environment(\.colorScheme, .light)
        }
    }

    private final class Loader: @unchecked Sendable {
        private let lock = NSLock()
        private var calls = 0
        private var failedSizes: Set<Int> = []
        var count: Int { lock.lock(); defer { lock.unlock() }; return calls }
        func fail(_ size: Int, enabled: Bool) {
            lock.lock(); defer { lock.unlock() }
            if enabled { failedSizes.insert(size) } else { failedSizes.remove(size) }
        }
        func load(_ item: LauncherItem, pixels: Int) -> CGImage? {
            lock.lock()
            calls += 1
            let fail = failedSizes.contains(pixels)
            lock.unlock()
            guard !fail, let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                                 bytesPerRow: pixels * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))
            return context.makeImage()
        }
    }

    @MainActor private func waitForBitmap(_ asset: PaletteIconAsset, pixels: Int) async {
        let ready = expectation(description: "Bitmap ready at \(pixels) pixels")
        let subscription = asset.$bitmap.compactMap { $0 }.filter { $0.width == pixels }.first().sink { _ in ready.fulfill() }
        await fulfillment(of: [ready], timeout: 3)
        withExtendedLifetime(subscription) {}
    }

    func testVisibleAssetIdentitySurvivesCatalogCachePressure() async {
        await MainActor.run {
            let loader = Loader()
            let cache = PaletteIconCache(loader: { loader.load($0, pixels: $1) })
            let visible = LauncherItem(name: "Visible", path: "/Synthetic/Visible.app")
            let displayedAsset = cache.asset(for: visible, size: 48)
            // The APP catalog exceeds the 256-entry cache; a mounted tile still owns its asset.
            for index in 0..<380 {
                _ = cache.asset(for: LauncherItem(name: "App \(index)", path: "/Synthetic/\(index).app"), size: 48)
            }
            XCTAssertTrue(displayedAsset === cache.asset(for: visible, size: 48),
                          "Hovering must not replace a displayed icon with a new, empty asset")
        }
    }

    @MainActor func testEvictionKeepsReadyBitmapWithoutReloadAndDoesNotRetainUnusedAssets() async throws {
        let entries = NSCache<NSString, PaletteIconAsset>()
        let loader = Loader()
        let cache = PaletteIconCache(entries: entries, loader: { loader.load($0, pixels: $1) })
        let item = LauncherItem(name: "Visible", path: "/Synthetic/Visible.app")
        var displayed: PaletteIconAsset? = cache.asset(for: item, size: 48)
        weak let observed = displayed
        await waitForBitmap(try XCTUnwrap(displayed), pixels: 96)
        let bitmap = try XCTUnwrap(displayed?.bitmap)
        entries.removeAllObjects()
        for _ in 0..<100 {
            let refreshed = cache.asset(for: item, size: 48)
            XCTAssertTrue(refreshed === displayed)
            XCTAssertTrue(refreshed.bitmap === bitmap)
        }
        XCTAssertEqual(loader.count, 1)
        displayed = nil
        XCTAssertNil(observed, "The weak identity registry must not retain off-screen images indefinitely")
    }

    @MainActor func testFailedResolutionUpgradeKeepsOldBitmapAndCanRetry() async throws {
        let loader = Loader()
        loader.fail(128, enabled: true)
        let cache = PaletteIconCache(loader: { loader.load($0, pixels: $1) })
        let item = LauncherItem(name: "Visible", path: "/Synthetic/Visible.app")
        let displayed = cache.asset(for: item, size: 32)
        await waitForBitmap(displayed, pixels: 64)
        let original = try XCTUnwrap(displayed.bitmap)
        XCTAssertTrue(cache.asset(for: item, size: 64) === displayed)
        XCTAssertTrue(displayed.bitmap === original, "Do not clear the image while preparing higher resolution")
        for _ in 0..<100 {
            if displayed.requestedPixels == 64 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(displayed.requestedPixels, 64)
        XCTAssertTrue(displayed.bitmap === original)
        loader.fail(128, enabled: false)
        XCTAssertTrue(cache.asset(for: item, size: 64) === displayed)
        await waitForBitmap(displayed, pixels: 128)
        XCTAssertEqual(loader.count, 3)
    }

    @MainActor func testChangedApplicationPathGetsANewAsset() async {
        let cache = PaletteIconCache(loader: { _, _ in nil })
        let old = LauncherItem(name: "App", path: "/Old/App.app", bundleIdentifier: "test.app")
        let moved = LauncherItem(name: "App", path: "/New/App.app", bundleIdentifier: "test.app")
        let original = cache.asset(for: old, size: 48)
        XCTAssertFalse(original === cache.asset(for: moved, size: 48))
    }

    @MainActor func testCatalogIconsStayReadyAfterAllPageAndTabOwnersAreDestroyed() async throws {
        let entries = NSCache<NSString, PaletteIconAsset>()
        let loader = Loader()
        let cache = PaletteIconCache(entries: entries, loader: { loader.load($0, pixels: $1) })
        let items = (0..<380).map { LauncherItem(name: "App \($0)", path: "/Synthetic/\($0).app") }
        cache.prepareCatalog(items, size: 48)
        for item in items { await waitForBitmap(cache.asset(for: item, size: 48), pixels: 96) }
        // Unlike the mounted-tile regression, neither a view nor this test keeps asset owners.
        // Revisit every page in reverse order and switch away/back after NSCache evicts everything.
        entries.removeAllObjects()
        for item in items.reversed() {
            XCTAssertNotNil(cache.asset(for: item, size: 48).bitmap, "Re-entering \(item.name) showed a placeholder")
        }
        cache.prepareCatalog(items, size: 48)
        entries.removeAllObjects()
        for item in items { XCTAssertNotNil(cache.asset(for: item, size: 48).bitmap) }
        XCTAssertEqual(loader.count, 380, "Revisiting pages and tabs must not restart icon loading")
        XCTAssertEqual(cache.retainedCost, 380 * 96 * 96 * 4)
    }

    @MainActor func testRemovedCatalogIconIsReleasedWithoutDiscardingRemainingIcons() async throws {
        let entries = NSCache<NSString, PaletteIconAsset>()
        let loader = Loader()
        let cache = PaletteIconCache(entries: entries, loader: { loader.load($0, pixels: $1) })
        let items = (0..<2).map { LauncherItem(name: "App \($0)", path: "/Synthetic/\($0).app") }
        cache.prepareCatalog(items, size: 48)
        for item in items { await waitForBitmap(cache.asset(for: item, size: 48), pixels: 96) }
        weak let removed = cache.asset(for: items[0], size: 48)
        entries.removeAllObjects()
        cache.prepareCatalog([items[1]], size: 48)
        XCTAssertNil(removed)
        XCTAssertNotNil(cache.asset(for: items[1], size: 48).bitmap)
        XCTAssertEqual(cache.retainedCost, 96 * 96 * 4)
    }

    @MainActor func testCatalogRetentionBudgetIncludesUpgradesAndEvictsLeastRecentlyUsed() async throws {
        let entries = NSCache<NSString, PaletteIconAsset>()
        let loader = Loader()
        let limit = 2 * 64 * 64 * 4
        let cache = PaletteIconCache(entries: entries, retentionLimit: limit, loader: { loader.load($0, pixels: $1) })
        let items = (0..<3).map { LauncherItem(name: "App \($0)", path: "/Synthetic/\($0).app") }
        cache.prepareCatalog(items, size: 32)
        for item in items.prefix(2) { await waitForBitmap(cache.asset(for: item, size: 32), pixels: 64) }
        weak let oldest = cache.asset(for: items[0], size: 32)
        _ = cache.asset(for: items[1], size: 32) // Make item 0 the least recent again.
        entries.removeAllObjects()
        await waitForBitmap(cache.asset(for: items[2], size: 32), pixels: 64)
        XCTAssertNil(oldest)
        XCTAssertEqual(cache.retainedCost, limit)
        let upgraded = cache.asset(for: items[2], size: 64)
        XCTAssertNotNil(upgraded.bitmap, "An upgrade must keep the previous resolution visible")
        await waitForBitmap(upgraded, pixels: 128)
        XCTAssertLessThanOrEqual(cache.retainedCost, limit)
    }

    @MainActor func testWarmUpKeepsTheRecencyOfIconsAPageShowed() async throws {
        let entries = NSCache<NSString, PaletteIconAsset>()
        let loader = Loader()
        let limit = 2 * 64 * 64 * 4
        let cache = PaletteIconCache(entries: entries, retentionLimit: limit, loader: { loader.load($0, pixels: $1) })
        let items = (0..<3).map { LauncherItem(name: "App \($0)", path: "/Synthetic/\($0).app") }
        cache.prepareCatalog(Array(items.prefix(2)), size: 32)
        weak let shown = cache.asset(for: items[0], size: 32) // A page displays the first icon.
        await waitForBitmap(try XCTUnwrap(shown), pixels: 64)
        for _ in 0..<20 { await Task.yield() }
        // An app launches: the catalog grows and warm-up walks every icon again.
        cache.prepareCatalog(items, size: 32)
        for _ in 0..<20 { await Task.yield() }
        entries.removeAllObjects()
        XCTAssertNotNil(shown, "Warm-up must not rank the shown icon below icons nobody has looked at")
        XCTAssertEqual(cache.retainedCost, limit)
    }

    @MainActor func testLaunchReloadsAnIconOnlyAfterTheBundleChanged() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("DockPaletteIconTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let info = directory.appendingPathComponent("Probe.app/Contents/Info.plist")
        try FileManager.default.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("<plist/>".utf8).write(to: info)
        let loader = Loader()
        let cache = PaletteIconCache(loader: { loader.load($0, pixels: $1) })
        let item = LauncherItem(name: "Probe", path: directory.appendingPathComponent("Probe.app").path)
        cache.prepareCatalog([item], size: 32)
        let asset = cache.asset(for: item, size: 32)
        await waitForBitmap(asset, pixels: 64)
        let loads = loader.count
        XCTAssertFalse(cache.reloadIfSourceChanged(item), "Relaunching an unchanged app must not decode its icon again")
        XCTAssertEqual(loader.count, loads)

        // An updater rewrites the bundle; the next launch reloads the same asset in place.
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(120)], ofItemAtPath: info.path)
        XCTAssertTrue(cache.reloadIfSourceChanged(item))
        XCTAssertNotNil(asset.bitmap, "The old icon stays visible while the new one loads")
        let deadline = Date().addingTimeInterval(3)
        while loader.count == loads && Date() < deadline { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(loader.count, loads + 1)
        XCTAssertTrue(cache.asset(for: item, size: 32) === asset)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(cache.reloadIfSourceChanged(item), "The new date is recorded with the new bitmap")
    }

    @MainActor func testRenderedPageKeepsEveryIconThroughEvictionHoverAndTranslation() async throws {
        let entries = NSCache<NSString, PaletteIconAsset>()
        let loader = Loader()
        let cache = PaletteIconCache(entries: entries, loader: { loader.load($0, pixels: $1) })
        let items = (0..<80).map { LauncherItem(name: "App \($0)", path: "/Synthetic/\($0).app") }
        let metrics = PaletteLayout.metrics(columns: 10, iconSize: 48, iconSpacing: 0, showsAppNames: false)
        let interaction = PaletteInteraction()
        let renderer = ImageRenderer(content: GridSnapshot(items: items, metrics: metrics, cache: cache, interaction: interaction))
        renderer.scale = 1
        _ = try XCTUnwrap(renderer.cgImage)
        for item in items { await waitForBitmap(cache.asset(for: item, size: 48), pixels: 96) }
        // Refresh the renderer while the mounted icon views still own the ready assets.
        _ = try XCTUnwrap(renderer.cgImage)
        entries.removeAllObjects()
        for (selection, offset) in [(items[5].id as String?, CGFloat(-26)), (items[79].id as String?, CGFloat(18)), (nil, CGFloat(0))] {
            renderer.content = GridSnapshot(items: items, metrics: metrics, cache: cache, interaction: interaction,
                                            selectedID: selection, translation: offset)
            let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            for index in items.indices {
                let x = Int(CGFloat(index % 10) * metrics.tileWidth + metrics.tileWidth / 2 + offset)
                let y = Int(12 + CGFloat(index / 10) * metrics.tileHeight + metrics.topInset + metrics.iconSize / 2)
                guard (0..<bitmap.pixelsWide).contains(x) else { continue }
                let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                XCTAssertGreaterThan(color.alphaComponent, 0.9, "Icon \(index) disappeared")
                XCTAssertGreaterThan(color.redComponent, 0.8, "Icon \(index) reverted to a placeholder")
                XCTAssertLessThan(color.greenComponent, 0.3)
                XCTAssertLessThan(color.blueComponent, 0.3)
            }
        }
        XCTAssertEqual(loader.count, 80, "Hover/translation must not restart loading ready icons")
    }
}
