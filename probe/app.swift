// ProbeA: a red window. ProbeB: a blue one, a link's handler (probeb://) and the log of what it is told.
import AppKit
let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as! String, isB = name == "ProbeB"
let path = "/tmp/probe/\(name).log"; FileManager.default.createFile(atPath: path, contents: nil)
let h = FileHandle(forWritingAtPath: path)!, t0 = ProcessInfo.processInfo.systemUptime
func log(_ s: String) { h.seekToEndOfFile(); h.write(String(format: "%8.3f %@\n", ProcessInfo.processInfo.systemUptime - t0, s).data(using: .utf8)!) }
func text(_ f: String) -> String { ((try? String(contentsOfFile: "/tmp/probe/" + f, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
func list() -> [[String: Any]] { CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? [] }
func rect(_ w: [String: Any]) -> CGRect { CGRect(dictionaryRepresentation: w["kCGWindowBounds"] as! CFDictionary)! }
final class D: NSObject, NSApplicationDelegate {
  var main: NSWindow!, last = "", cmd = "", timer: Timer?
  func applicationDidFinishLaunching(_ n: Notification) {
    let s = NSScreen.main!.visibleFrame
    main = NSWindow(contentRect: NSRect(x: s.minX + 170, y: s.minY + 120, width: s.width - 330, height: s.height - 220), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
    main.title = name; main.backgroundColor = isB ? .systemBlue : .systemRed; main.isReleasedWhenClosed = false; main.makeKeyAndOrderFront(nil)
    guard isB else { return }
    NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(url(_:_:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
      log("FRONT \((n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.localizedName ?? "?")") }
    timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { _ in
      let c = text("cmd"); if c != self.cmd { self.cmd = c; log("== \(c)"); self.last = "" }
      let s = self.state(); if s != self.last { self.last = s; log(s) } } }
  func state() -> String {
    list().compactMap { w -> String? in
      let o = w["kCGWindowOwnerName"] as? String ?? "?"; guard o.hasPrefix("Probe") else { return nil }
      let b = rect(w); return "\(o.last!)=" + (b.width > main.frame.width * 0.9 ? "STAGE" : b.width < main.frame.width * 0.45 ? "strip" : "mid") + "@\(Int(b.minX / 20) * 20)"
    }.joined(separator: " ") + " | active=\(NSApp.isActive ? 1 : 0) visible=\(main.isVisible ? 1 : 0)" }
  // What Cra could tell a click on the desktop by: every window under the pointer, and how long ago the button went down.
  func facts() { guard let p = CGEvent(source: nil)?.location else { return log("no pointer") }
    let st = CGEventSourceStateID.combinedSessionState
    log(String(format: "  pointer %.0f,%.0f down %.3f s ago, up %.3f s ago, key %.3f s ago, buttons %d, front %@", p.x, p.y,
      CGEventSource.secondsSinceLastEventType(st, eventType: .leftMouseDown), CGEventSource.secondsSinceLastEventType(st, eventType: .leftMouseUp),
      CGEventSource.secondsSinceLastEventType(st, eventType: .keyDown), NSEvent.pressedMouseButtons, NSWorkspace.shared.frontmostApplication?.localizedName ?? "-"))
    for w in list() { let b = rect(w), l = w["kCGWindowLayer"] as! Int; let under = b.contains(p)
      if under || l == 0 { log("  \(under ? "UNDER" : "     ") \(w["kCGWindowOwnerName"] as? String ?? "?") layer \(l) \(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))x\(Int(b.height)) alpha \(w["kCGWindowAlpha"] ?? "-")") } } }
  func applicationWillBecomeActive(_ n: Notification) { guard isB else { return }; let e = NSApp.currentEvent
    log("WILL type=\(e?.type.rawValue ?? 0) data2=\(e?.type == .appKitDefined ? String(e!.data2, radix: 16) : "-")"); facts()
    guard text("mode") == "hide", e?.type == .appKitDefined, e!.data2 & 0x400 != 0, main.isVisible else { return }
    log("out"); main.orderOut(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { log("back, active=\(NSApp.isActive)"); self.main.orderBack(nil); self.main.makeKeyAndOrderFront(nil) } }
  func applicationDidBecomeActive(_ n: Notification) { if isB { log("DID") } }
  func applicationDidResignActive(_ n: Notification) { if isB { log("RESIGN") } }
  @objc func url(_ e: NSAppleEventDescriptor, _ r: NSAppleEventDescriptor) { log("LINK") }
}
let app = NSApplication.shared; app.setActivationPolicy(.regular); let d = D(); app.delegate = d; app.run()
