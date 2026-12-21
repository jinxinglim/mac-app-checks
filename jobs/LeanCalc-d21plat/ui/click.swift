import CoreGraphics
import Foundation
// click <x> <y> [left|right|ctrl]
let a = CommandLine.arguments
let p = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
let mode = a.count > 3 ? a[3] : "left"
let src = CGEventSource(stateID: .hidSystemState)
func mouse(_ t: CGEventType, _ b: CGMouseButton, _ f: CGEventFlags) {
    let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: b)
    e?.flags = f
    e?.post(tap: .cghidEventTap)
}
var flags: CGEventFlags = []
if mode == "ctrl" {
    flags = .maskControl
    let k = CGEvent(keyboardEventSource: src, virtualKey: 0x3B, keyDown: true); k?.flags = .maskControl; k?.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.08)
}
mouse(.mouseMoved, .left, flags); Thread.sleep(forTimeInterval: 0.12)
if mode == "right" {
    mouse(.rightMouseDown, .right, flags); Thread.sleep(forTimeInterval: 0.08); mouse(.rightMouseUp, .right, flags)
} else {
    mouse(.leftMouseDown, .left, flags); Thread.sleep(forTimeInterval: 0.08); mouse(.leftMouseUp, .left, flags)
}
Thread.sleep(forTimeInterval: 0.08)
if mode == "ctrl" { CGEvent(keyboardEventSource: src, virtualKey: 0x3B, keyDown: false)?.post(tap: .cghidEventTap) }
Thread.sleep(forTimeInterval: 0.1)
