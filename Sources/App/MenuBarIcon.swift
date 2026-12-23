import AppKit

enum IconState { case ready, exporting, problem }

/// The menu bar icon, 18 points, drawn here as a template so macOS tints it for the menu bar. A sun on
/// a horizon over a glass wave. While a wallpaper is drawn the sun is a ring; a problem turns it into
/// an exclamation mark.
enum MenuBarIcon {
    static func image(_ state: IconState) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            func stroke(_ width: CGFloat, _ build: (NSBezierPath) -> Void) {
                let path = NSBezierPath()
                path.lineWidth = width
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                build(path)
                path.stroke()
            }
            switch state {
            case .ready:
                let sun = NSBezierPath()
                sun.appendArc(withCenter: NSPoint(x: 9, y: 8.2), radius: 4.3, startAngle: 180, endAngle: 360)
                sun.close()
                sun.fill()
            case .exporting:
                stroke(1.5) { $0.appendArc(withCenter: NSPoint(x: 9, y: 8.2), radius: 3.9, startAngle: 180, endAngle: 360) }
            case .problem:
                stroke(1.8) { $0.move(to: NSPoint(x: 9, y: 1.9)); $0.line(to: NSPoint(x: 9, y: 4.8)) }
                NSBezierPath(ovalIn: NSRect(x: 8, y: 6.4, width: 2, height: 2)).fill()
            }
            stroke(1.4) { $0.move(to: NSPoint(x: 1.7, y: 10.4)); $0.line(to: NSPoint(x: 16.3, y: 10.4)) }
            stroke(1.4) {
                $0.move(to: NSPoint(x: 3.4, y: 14.2))
                $0.curve(to: NSPoint(x: 9, y: 14.2), controlPoint1: NSPoint(x: 5.2, y: 12.5), controlPoint2: NSPoint(x: 7.2, y: 12.5))
                $0.curve(to: NSPoint(x: 14.6, y: 14.2), controlPoint1: NSPoint(x: 10.8, y: 15.9), controlPoint2: NSPoint(x: 12.8, y: 15.9))
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = switch state {
        case .ready: "HorizonGlass"
        case .exporting: "HorizonGlass, drawing a wallpaper"
        case .problem: "HorizonGlass, needs attention"
        }
        return image
    }
}
