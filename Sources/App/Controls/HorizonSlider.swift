import SwiftUI

/// An upright slider beside the preview whose thumb is level with the horizon in the picture. It follows
/// up and down only. Hold Option for fine steps, double-click for the default.
struct HorizonSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let standard: Double
    @State private var anchor: DragScale.Anchor?
    @FocusState private var focused: Bool
    @State private var keyboardUsed = false

    static let step = 0.01
    static let width: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            // The full height is the picture's, 0 at the bottom. The track covers the usable part of it.
            let height = geo.size.height
            let scale = DragScale(range: range, from: height * (1 - range.lowerBound), to: height * (1 - range.upperBound), step: Self.step)
            let y = scale.position(of: value)
            ZStack(alignment: .top) {
                Capsule().fill(.quaternary).frame(width: 4, height: scale.from - scale.to).offset(y: scale.to)
                Capsule().fill(Color.accentColor).frame(width: 4, height: scale.from - y).offset(y: y)
                Capsule().fill(.white)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .frame(width: 20, height: 12)
                    .overlay { Capsule().strokeBorder(Color.accentColor, lineWidth: 2).padding(-2).opacity(focused && keyboardUsed ? 1 : 0) }
                    .offset(y: y - 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { drag in
                    value = scale.drag(from: drag.startLocation.y, to: drag.location.y, value: value,
                                       fine: NSEvent.modifierFlags.contains(.option), anchor: &anchor)
                }
                .onEnded { _ in anchor = nil })
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = standard })
        }
        .frame(width: Self.width)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            keyboardUsed = true
            let step = press.modifiers.contains(.option) ? Self.step / 10 : Self.step
            value = min(max(value + (press.key == .upArrow ? step : -step), range.lowerBound), range.upperBound)
            return .handled
        }
        .onChange(of: focused) { keyboardUsed = false }
        .help("Drag up or down to move the horizon. Hold Option for fine steps. Double-click for the default.")
        .accessibilityElement()
        .accessibilityLabel("Height of the horizon")
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            value = min(max(value + (direction == .increment ? 0.05 : -0.05), range.lowerBound), range.upperBound)
        }
    }
}
