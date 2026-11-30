// DEV TOOL — selftest checks for the mood picker: every part of a face is a click target.
import AppKit
import SwiftUI

@MainActor
enum MoodSelfTest {
    // Layout of MoodPicker at size 22: each cell is the face plus 2 pt of padding on every side (26 pt),
    // and the cells are 4 pt apart. A face with level n starts at x = 30 * (n - 1).
    private static let size: CGFloat = 22
    private static let cell: CGFloat = 26
    private static let gap: CGFloat = 4

    /// Hosts the real picker in an offscreen window and returns what a test needs to click it.
    private static func host(_ store: Store) -> (window: NSWindow, height: CGFloat) {
        let width = 5 * cell + 4 * gap
        let view = NSHostingView(rootView: MoodPicker(theme: .graphite(.light), size: size).environmentObject(store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: cell),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))   // on the screen list, but far from sight
        window.orderFrontRegardless()
        window.layoutIfNeeded()
        return (window, cell)
    }

    /// A real click: mouse down, then mouse up, at a point in the picker (x from the left, y from the top).
    private static func click(_ window: NSWindow, x: CGFloat, y: CGFloat, height: CGFloat) {
        let at = NSPoint(x: x, y: height - y)   // window coordinates start at the bottom
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                window.sendEvent(e)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))   // let SwiftUI handle the event
        }
    }

    static func run(_ check: SelfTest.Check) {
        // Control: a click on a drawn part (the left eye) must work. It proves the test delivers real clicks.
        let outline = Store(persistence: MemoryPersistence())
        let (outlineWindow, outlineH) = host(outline)
        click(outlineWindow, x: 9.5, y: 11.4, height: outlineH)
        check(outline.mood(outline.selectedDay) == 1, "a click on the left eye of face 1 selects it")
        // The same face is now filled. A click on its middle keeps it selected (it must not clear it).
        click(outlineWindow, x: cell / 2, y: cell * 0.5, height: outlineH)
        check(outline.mood(outline.selectedDay) == 1, "a click on the middle of a selected face keeps it selected")

        // Click inside an unselected face, where nothing is drawn (between the eyes and the mouth).
        for level in 1...5 {
            let store = Store(persistence: MemoryPersistence())
            let (window, h) = host(store)
            let left = CGFloat(level - 1) * (cell + gap)
            click(window, x: left + cell / 2, y: cell * 0.5, height: h)
            check(store.mood(store.selectedDay) == level, "a click on the empty middle of face \(level) selects it")
        }

        // Click the padding ring of a face (inside its cell, outside the circle).
        let ring = Store(persistence: MemoryPersistence())
        let (ringWindow, ringH) = host(ring)
        click(ringWindow, x: cell + gap + 1, y: 1, height: ringH)
        check(ring.mood(ring.selectedDay) == 2, "a click in the corner of a face cell selects it")

        // A face that is already selected still takes a click, and the choice can move to another face.
        let moved = Store(persistence: MemoryPersistence())
        let (movedWindow, movedH) = host(moved)
        click(movedWindow, x: cell / 2, y: cell * 0.5, height: movedH)
        click(movedWindow, x: 2 * (cell + gap) + cell / 2, y: cell * 0.5, height: movedH)
        check(moved.mood(moved.selectedDay) == 3, "a click on another face moves the choice")

        // The gap between two faces is not a target.
        let between = Store(persistence: MemoryPersistence())
        let (betweenWindow, betweenH) = host(between)
        click(betweenWindow, x: cell + gap / 2, y: cell * 0.5, height: betweenH)
        check(between.mood(between.selectedDay) == nil, "a click between two faces selects nothing")
    }
}
