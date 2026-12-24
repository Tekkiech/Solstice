import SwiftUI

/// Tabs with a glass selector that slides between them and can be dragged by hand, settling on the
/// nearest one when let go. ⌘1 to ⌘6 switch too. Before macOS 26 the selector is frosted material.
///
/// One gesture handles clicks and drags. Buttons for the tabs would take the mouse before a drag starts.
struct GlassTabBar: View {
    @Binding var selection: StudioPage
    /// The selector's leading edge while it is being dragged.
    @State private var dragged: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let pages = StudioPage.allCases

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width / CGFloat(pages.count), limit = geo.size.width - width
            ZStack(alignment: .leading) {
                selector
                    .frame(width: width, height: geo.size.height)
                    .scaleEffect(dragged == nil ? 1 : 1.06)
                    .offset(x: dragged ?? CGFloat(pages.firstIndex(of: selection) ?? 0) * width)
                HStack(spacing: 0) {
                    ForEach(pages) { page in
                        VStack(spacing: 2) {
                            Image(systemName: page.symbol).font(.system(size: 14, weight: .medium)).frame(height: 18)
                            Text(page.title).font(.caption)
                        }
                        .foregroundStyle(page == selection ? .primary : .secondary)
                        .frame(width: width, height: geo.size.height)
                    }
                }
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    guard dragged != nil || abs(drag.translation.width) > 3 else { return }
                    withAnimation(.interactiveSpring(response: 0.2, dampingFraction: 0.85)) {
                        dragged = min(max(drag.location.x - width / 2, 0), limit)
                    }
                }
                .onEnded { drag in
                    // A click lands where it was made. A drag lands where it was heading, so a flick works.
                    let x = dragged == nil ? drag.location.x : drag.predictedEndLocation.x
                    let index = Int((min(max(x - width / 2, 0), limit) / width).rounded())
                    withAnimation(slide) {
                        selection = pages[min(max(index, 0), pages.count - 1)]
                        dragged = nil
                    }
                })
        }
        .frame(height: 44)
        .padding(4)
        .background(.quaternary.opacity(0.6), in: Capsule())
        .background { shortcuts }
        .accessibilityRepresentation {
            Picker("Page", selection: $selection) { ForEach(pages) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
        }
    }

    private var slide: Animation { reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.4, dampingFraction: 0.74) }

    @ViewBuilder private var selector: some View {
        if #available(macOS 26.0, *) {
            Capsule().fill(Color.accentColor.opacity(0.12))
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.25)).interactive(), in: Capsule())
        } else {
            Capsule().fill(.regularMaterial)
                .overlay(Capsule().fill(Color.accentColor.opacity(0.15)))
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        }
    }

    /// Invisible buttons, because the labels take no clicks.
    private var shortcuts: some View {
        ZStack {
            ForEach(Array(pages.enumerated()), id: \.element) { index, page in
                Button("") { withAnimation(slide) { selection = page } }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}
