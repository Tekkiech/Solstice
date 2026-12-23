import XCTest

final class DragTests: XCTestCase {
    private let sideways = DragScale(range: 0...24, from: 12, to: 372, step: 0.25)  // 15 points an hour
    private let upright = DragScale(range: 0.15...0.85, from: 340, to: 60, step: 0.01)  // 4 points a step, up is more

    func testThumbStaysUnderThePointer() {
        var anchor: DragScale.Anchor?
        // Taken hold of 5 points right of the thumb's centre, which is at 12:00. The first event is late.
        XCTAssertEqual(sideways.drag(from: 197, to: 212, value: 12, fine: false, anchor: &anchor), 13)
        XCTAssertEqual(sideways.drag(from: 197, to: 287, value: 13, fine: false, anchor: &anchor), 18)
        XCTAssertEqual(sideways.drag(from: 197, to: 197, value: 18, fine: false, anchor: &anchor), 12)
    }

    func testUpIsMore() {
        var anchor: DragScale.Anchor?
        XCTAssertEqual(upright.drag(from: 200, to: 160, value: 0.5, fine: false, anchor: &anchor), 0.6, accuracy: 1e-9)
        XCTAssertEqual(upright.drag(from: 200, to: 280, value: 0.6, fine: false, anchor: &anchor), 0.3, accuracy: 1e-9)
    }

    func testOptionIsTenTimesFinerAndNeverJumps() {
        var anchor: DragScale.Anchor?
        var value = sideways.drag(from: 192, to: 252, value: 12, fine: false, anchor: &anchor)
        XCTAssertEqual(value, 16)
        // Option goes down without moving: nothing changes. Then an hour's travel is six minutes.
        value = sideways.drag(from: 192, to: 252, value: value, fine: true, anchor: &anchor)
        XCTAssertEqual(value, 16)
        value = sideways.drag(from: 192, to: 267, value: value, fine: true, anchor: &anchor)
        XCTAssertEqual(value, 16.1, accuracy: 1e-9)
        // Option comes up: no jump, only rounding to the coarse step.
        value = sideways.drag(from: 192, to: 267, value: value, fine: false, anchor: &anchor)
        XCTAssertEqual(value, 16, accuracy: 1e-9)
    }

    func testEndsAndClicks() {
        var anchor: DragScale.Anchor?
        XCTAssertEqual(sideways.drag(from: 192, to: 5000, value: 12, fine: false, anchor: &anchor), 24)
        XCTAssertEqual(sideways.drag(from: 192, to: -5000, value: 24, fine: false, anchor: &anchor), 0)
        XCTAssertEqual(sideways.value(at: 102), 6)
        XCTAssertEqual(sideways.value(at: 0), 0)
        XCTAssertEqual(sideways.position(of: 6), 102)
        XCTAssertEqual(upright.position(of: 0.85), 60)
    }
}
