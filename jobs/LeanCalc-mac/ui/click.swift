import CoreGraphics
import Foundation
let a = CommandLine.arguments
let p = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
for (kind, wait) in [(CGEventType.mouseMoved, 0.1), (.leftMouseDown, 0.08), (.leftMouseUp, 0.1)] {
    CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: wait)
}
