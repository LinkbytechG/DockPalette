import SwiftUI
import DockPaletteCore

struct LayoutNumberControl: View {
    let title: String
    @Binding var selection: Int
    let range: ClosedRange<Int>
    let suffix: String

    var body: some View {
        HStack(spacing: 4) {
            ScrollableNumberMenu(title: title, selection: $selection, range: range, suffix: suffix)
                .frame(width: suffix == "px" ? 76 : 62, height: 30)
            VStack(spacing: 0) {
                stepButton(increment: true)
                Divider()
                stepButton(increment: false)
            }
            .frame(width: 22, height: 30)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.09)))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }.fixedSize()
    }

    private func stepButton(increment: Bool) -> some View {
        Button {
            selection = min(range.upperBound, max(range.lowerBound, selection + (increment ? 1 : -1)))
        } label: {
            Image(systemName: increment ? "chevron.up" : "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(NumberButtonStyle(cornerRadius: 0))
        .disabled(increment ? selection >= range.upperBound : selection <= range.lowerBound)
        .accessibilityLabel("\(increment ? "增加" : "减少")\(title)")
        .help("\(title)：\(increment ? "加" : "减") 1")
    }
}

private struct NumberButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 6
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.14 : 0),
                        in: RoundedRectangle(cornerRadius: cornerRadius))
    }
}

private struct ScrollableNumberMenu: View {
    @Environment(\.paletteTheme) private var theme
    let title: String
    @Binding var selection: Int
    let range: ClosedRange<Int>
    let suffix: String
    @State private var isExpanded = false
    @State private var isHovered = false

    var body: some View {
        Button { isExpanded.toggle() } label: {
            HStack(spacing: 4) {
                Text("\(selection) \(suffix)").monospacedDigit().lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.primary.opacity(isHovered || isExpanded ? 0.10 : 0.06), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isExpanded ? theme.color.opacity(0.7) : .primary.opacity(0.09)))
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(NumberButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(title).accessibilityValue("\(selection) \(suffix)")
        .help("选择\(title)，列表可上下滚动")
        .popover(isPresented: $isExpanded, arrowEdge: .bottom) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(range), id: \.self) { value in
                            Button {
                                selection = value
                                isExpanded = false
                            } label: {
                                HStack {
                                    Text("\(value) \(suffix)").monospacedDigit()
                                    Spacer()
                                    if selection == value {
                                        Image(systemName: "checkmark").fontWeight(.semibold)
                                    }
                                }
                                .padding(.horizontal, 10).frame(height: 28)
                                .frame(maxWidth: .infinity)
                                .background(selection == value ? theme.color.opacity(0.15) : .clear,
                                            in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).id(value)
                            .accessibilityLabel("\(value) \(suffix)")
                            .accessibilityValue(selection == value ? "已选中" : "")
                        }
                    }.padding(.horizontal, 4)
                }
                .frame(width: 112, height: 8 * 28)
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
            }
            .font(.system(size: 12)).padding(.vertical, 6)
            .onExitCommand { isExpanded = false }
        }
    }
}
