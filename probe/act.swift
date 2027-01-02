import AppKit
// act click <x> <y> [count]: a click there, from the top left of the main display. act move <x> <y>
let a = CommandLine.arguments, p = CGPoint(x: Double(a[2])!, y: Double(a[3])!), n = a.count > 4 ? Int(a[4])! : 1
func post(_ t: CGEventType, _ c: Int = 1) { let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
  e.setIntegerValueField(.mouseEventClickState, value: Int64(c)); e.post(tap: .cghidEventTap) }
post(.mouseMoved); usleep(200_000)
if a[1] == "click" { for c in 1...n { post(.leftMouseDown, c); usleep(50_000); post(.leftMouseUp, c); usleep(90_000) } }
