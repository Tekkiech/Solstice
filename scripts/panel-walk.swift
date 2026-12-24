// Uses the panel and the studio of a running copy the way a person does, and prints one line per step for the gate.
//   swift scripts/panel-walk.swift <pid> [app to put in front before opening Solstice again]
// Needs the Accessibility permission for the terminal. Presses only what belongs to that copy.
import AppKit
import ApplicationServices

guard AXIsProcessTrusted() else { print("NOT ALLOWED"); exit(0) }
let pid = pid_t(CommandLine.arguments[1])!, app = AXUIElementCreateApplication(pid)

func get(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func find(_ name: String, in element: AXUIElement = app, depth: Int = 0) -> AXUIElement? {
    if [kAXTitleAttribute, kAXDescriptionAttribute, kAXSubroleAttribute].contains(where: { get(element, $0) as? String == name }) { return element }
    guard depth < 14 else { return nil }
    return (get(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).lazy.compactMap { find(name, in: $0, depth: depth + 1) }.first
}

var missing = false
func press(_ element: AXUIElement?) { if let element { AXUIElementPerformAction(element, kAXPressAction as CFString) } else { missing = true } }
func clickIcon() { press(get(app, "AXExtrasMenuBar").flatMap { get($0 as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] }?.first) }
/// What a click in the Dock, or on the app in Applications, does.
func openAgain() {
    if CommandLine.arguments.count > 2 {
        let other = URL(fileURLWithPath: CommandLine.arguments[2]), end = Date() + 5
        var since: Date?
        NSWorkspace.shared.open(other)
        // An app that is still starting takes the front once it is ready, whoever has it by then. So it has to be ready first.
        // macOS calls it launched long before that. Its window comes at the end.
        repeat {
            RunLoop.current.run(until: Date() + 0.05)
            let front = NSWorkspace.shared.frontmostApplication
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
            let ready = front?.bundleURL?.resolvingSymlinksInPath() == other.resolvingSymlinksInPath()
                && windows.contains { $0[kCGWindowOwnerPID as String] as? pid_t == front?.processIdentifier }
            since = ready ? since ?? Date() : nil
        } while Date().timeIntervalSince(since ?? .distantFuture) < 0.5 && Date() < end
    }
    NSWorkspace.shared.open(NSRunningApplication(processIdentifier: pid)!.bundleURL!)
}
func pressEsc() { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(pid) } }

func now() -> String {
    let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).filter {
        $0[kCGWindowOwnerPID as String] as? pid_t == pid && ($0[kCGWindowBounds as String] as! [String: Double])["Height"]! > 200
    }.map { ($0[kCGWindowBounds as String] as! [String: Double])["Width"]! > 1000 ? "studio on layer \($0[kCGWindowLayer as String]!)" : "panel" }
    let inDock = NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
    let menus = NSWorkspace.shared.menuBarOwningApplication?.processIdentifier == pid
    return ([inDock ? "Dock" : "no Dock", menus ? "own menus" : "other menus"] + windows).joined(separator: ", ")
}

/// Waits up to two seconds for the state, so a slow moment is no failure. Then it has to last, or another app took over.
func step(_ what: String, _ wanted: String, _ action: () -> Void) {
    missing = false
    action()
    let end = Date() + 2
    repeat { RunLoop.current.run(until: Date() + 0.1) } while now() != wanted && Date() < end
    RunLoop.current.run(until: Date() + 0.4)
    let state = now()
    print("\(state == wanted ? "PASS" : "FAIL")  \(what)\(state == wanted ? "" : "  (\(state)\(missing ? ", NOTHING TO PRESS" : ""))")")
}

step("a click on the icon opens the panel", "no Dock, other menus, panel") { clickIcon() }
step("Open Studio… closes it and opens an ordinary window with a Dock icon", "Dock, own menus, studio on layer 0") { press(find("Open Studio…")) }
step("closing the studio takes the Dock icon away", "no Dock, other menus") { press(find("AXCloseButton")) }
step("opening the app again opens the studio, with its own menus", "Dock, own menus, studio on layer 0") { openAgain() }
step("closed", "no Dock, other menus") { press(find("AXCloseButton")) }
step("and once more", "Dock, own menus, studio on layer 0") { openAgain() }  // it used to depend on the moment
step("minimised, it stays in the Dock", "Dock, own menus") { press(find("AXMinimizeButton")) }
step("opening the app again brings it back", "Dock, own menus, studio on layer 0") { openAgain() }
step("and closing it ends that too", "no Dock, other menus") { press(find("AXCloseButton")) }
step("the next click on the icon opens the panel again", "no Dock, other menus, panel") { clickIcon() }
step("Esc closes the panel", "no Dock, other menus") { pressEsc() }
step("the click after Esc opens it", "no Dock, other menus, panel") { clickIcon() }
clickIcon()
