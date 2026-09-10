import SwiftUI
import DockPaletteCore

/// The actual grid and settings preview share exact icon, name and indicator placement.
struct PaletteTileContent<Icon: View>: View {
    @Environment(\.paletteTheme) private var theme
    let name: String
    let running: Bool
    let metrics: PaletteLayout.GridMetrics
    var selected = false
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        VStack(spacing: 0) {
            icon().frame(width: metrics.iconSize, height: metrics.iconSize)
                .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
            if metrics.showsAppNames {
                Text(name).font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .lineLimit(1).truncationMode(.tail)
                    .frame(width: metrics.tileWidth - 2 * metrics.horizontalInset, height: metrics.nameHeight)
                    .padding(.top, metrics.nameSpacing)
            }
            RunningAppIndicator(running: running, theme: theme)
                .frame(height: metrics.indicatorBandHeight)
        }
        .padding(.top, metrics.topInset)
        .frame(width: metrics.tileWidth, height: metrics.tileHeight, alignment: .top)
    }
}
