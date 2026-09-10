import SwiftUI

struct LayoutNumberControl: View {
    let title: String
    @Binding var selection: Int
    let range: ClosedRange<Int>
    let suffix: String

    var body: some View {
        HStack(spacing: 4) {
            ScrollableNumberMenu(title: title, selection: $selection, range: range, suffix: suffix)
                .frame(width: suffix == "列" ? 64 : 76, height: 24)
            Stepper(title, value: $selection, in: range, step: 1)
                .labelsHidden().controlSize(.small).fixedSize()
                .help("\(title)：向上加 1，向下减 1")
        }
    }
}

private struct ScrollableNumberMenu: View {
    let title: String
    @Binding var selection: Int
    let range: ClosedRange<Int>
    let suffix: String
    @State private var isExpanded = false

    var body: some View {
        Button { isExpanded.toggle() } label: {
            HStack(spacing: 4) {
                Text("\(selection) \(suffix)").monospacedDigit()
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered).controlSize(.small)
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
                                .background(selection == value ? Color.teal.opacity(0.15) : .clear,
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
