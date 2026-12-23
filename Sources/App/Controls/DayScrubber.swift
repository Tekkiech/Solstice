import SwiftUI
import WallpaperEngine

/// The day from midnight to midnight, painted with the sky of the current look. Click to go to a time,
/// drag sideways to move through the day, hold Option for minutes. Marks show the Light and Dark stills.
struct DayScrubber: View {
    @Binding var hour: Double
    let colours: [Color]
    let light: Double
    let dark: Double
    let sun: SunPosition
    @State private var anchor: DragScale.Anchor?
    @State private var dragging = false
    @FocusState private var focused: Bool
    @State private var keyboardUsed = false

    static let step = 0.25
    private static let thumb: CGFloat = 20

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let scale = DragScale(range: 0...24, from: Self.thumb / 2 + 2, to: geo.size.width - Self.thumb / 2 - 2, step: Self.step)
                let x = scale.position(of: hour)
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: colours.isEmpty ? [.gray] : colours, startPoint: .leading, endPoint: .trailing))
                        .overlay(Capsule().strokeBorder(.primary.opacity(0.15)))
                    Circle().fill(.white)
                        .overlay(Circle().inset(by: 4).fill(colour(at: hour)))
                        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                        .frame(width: Self.thumb, height: Self.thumb)
                        .offset(x: x - Self.thumb / 2)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !dragging {
                            dragging = true
                            // On the thumb: take hold of it. Elsewhere: bring it here, then hold it.
                            if abs(drag.startLocation.x - x) > Self.thumb / 2 + 2 { hour = scale.value(at: drag.startLocation.x) }
                            anchor = nil
                        }
                        hour = scale.drag(from: drag.startLocation.x, to: drag.location.x, value: hour,
                                          fine: NSEvent.modifierFlags.contains(.option), anchor: &anchor)
                    }
                    .onEnded { _ in anchor = nil; dragging = false })
                .overlay(alignment: .topLeading) {
                    mark("sun.max.fill", at: scale.position(of: light), .yellow, geo.size.height)
                    mark("moon.fill", at: scale.position(of: dark), .indigo, geo.size.height)
                }
            }
            .frame(height: 24)
            .padding(.bottom, 13)  // room for the marks
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .overlay(alignment: .top) {
            Capsule().strokeBorder(Color.accentColor, lineWidth: 2).frame(height: 28).padding(.horizontal, -2).offset(y: -2)
                .opacity(focused && keyboardUsed ? 1 : 0)
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            keyboardUsed = true
            let step = press.modifiers.contains(.option) ? 1.0 / 60 : Self.step
            hour = min(max(hour + (press.key == .leftArrow ? -step : step), 0), 24)
            return .handled
        }
        .onChange(of: focused) { keyboardUsed = false }
        .help("Drag to move through the day. Hold Option to move by minutes.")
        .accessibilityElement()
        .accessibilityLabel("Time of day")
        .accessibilityValue("\(Self.time(hour)), \(Self.describe(sun))")
        .accessibilityAdjustableAction { direction in
            hour = min(max(hour + (direction == .increment ? 0.5 : -0.5), 0), 24)
        }
    }

    private func mark(_ symbol: String, at x: CGFloat, _ colour: Color, _ height: CGFloat) -> some View {
        Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(colour)
            .frame(width: 12, height: 12)
            .offset(x: x - 6, y: height + 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func colour(at hour: Double) -> Color {
        colours.isEmpty ? .gray : colours[min(max(Int((hour * 2).rounded()), 0), colours.count - 1)]
    }

    /// A time as the user's Mac writes it.
    static func time(_ hour: Double) -> String {
        let minutes = Int((hour * 60).rounded()) % (24 * 60)
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func describe(_ sun: SunPosition) -> String {
        let degrees = Int(abs(sun.altitude).rounded())
        return degrees == 0 ? "sun on the horizon" : "sun \(degrees)° \(sun.altitude > 0 ? "up" : "below the horizon")"
    }
}
