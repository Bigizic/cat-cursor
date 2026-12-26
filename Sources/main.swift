import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class Glass: NSView { // holds the drawing layer
    let stage: Stage; init(_ s: Stage) { stage = s; super.init(frame: .zero); layer = CALayer(); wantsLayer = true; layer!.addSublayer(s.root) }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = UserDefaults.standard, pointer = Pointer(), volume = Volume(), tuning = Tuning(), win = Overlay(), stage = Stage()
    var glass: Glass!, item: NSStatusItem!, sent = NSPoint(x: -1e6, y: -1e6), link: CADisplayLink?, monitors: [Any] = [], activity: NSObjectProtocol?
    let shortcuts = Shortcuts(); var custom: Customize?
    var slider: Slider?, pace: Slider?, term: DispatchSourceSignal?, guardian: Timer?, nap: Timer?, menuOpen = false
    let moves = [("Move", "move"), ("Left click", "left"), ("Right click", "right"), ("Middle click", "both"), ("Drag yarn", "drag"), ("Load", "load"), ("Scroll", "scroll"), ("Meow", "meow"), ("Purr", "gentle"), ("Fall over dizzy", "hard"), ("Sleep", "rest")]
    func on(_ k: String) -> Bool { store.bool(forKey: k) }
    var size: Double { store.double(forKey: "size") }
    var sizeKey: String { on("show") ? "size" : "pointerSize" } // the slider sizes whichever pointer is on screen
    var speed: Double? { store.object(forKey: "speed") as? Double }
    var up: Double { ProcessInfo.processInfo.systemUptime }
    let env = ProcessInfo.processInfo.environment // see debug()
    var cat: String { store.string(forKey: "cat") ?? "fluffy" }
    /// ⌘⇧↑ and ⌘⇧↓: the same as moving the size slider.
    func resize(by d: Double) {
        let v = min(max(((store.double(forKey: sizeKey) + d) / 5).rounded() * 5, 30), 300); if menuOpen { slider?.set(v); return }
        store.set(v, forKey: sizeKey); tune(); config()
    }
    func tune() { tuning.size(!on("show") && store.double(forKey: "pointerSize") != 100 ? store.double(forKey: "pointerSize") : nil); tuning.speed(percent: speed) }

    func applicationDidFinishLaunching(_ n: Notification) {
        replaceOthers()
        store.register(defaults: ["show": true, "size": 100.0, "pointerSize": 100.0, "coat": "black", "yarn": false, "sound": false, "hide": true, "spot": true, "cat": "fluffy", "shapes": true, "keys": true])
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "The cat follows the pointer")
        glass = Glass(stage); win.contentView = glass; stage.over = { [weak self] in self?.win.ignoresMouseEvents = !$0 }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); item.button?.image = catIcon(); item.button?.toolTip = "Cat Cursor"
        let m = NSMenu(); m.delegate = self; m.autoenablesItems = false; item.menu = m
        signal(SIGTERM, SIG_IGN); term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); term?.setEventHandler { NSApp.terminate(nil) }; term?.resume()
        volume.changed = { [weak self] up in self?.stage.volume(up); self?.wake() }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown, .scrollWheel]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] in self?.take($0) }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.take(e); return e.window === self?.win ? nil : e }) { monitors.append(l) }
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.activeSpaceDidChangeNotification] { nc.addObserver(self, selector: #selector(refresh), name: name, object: nil) }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        shortcuts.pressed = { [weak self] up in self?.resize(by: up ? 10 : -10) }; shortcuts.set(on("keys"))
        refresh(); if !on("welcomed"), env["CATCURSOR_DEBUG"] == nil { greet(installed: Bundle.main.bundlePath.contains("/Applications/")) }; debug()
    }
    /// Opening the app again, say from Launchpad, shows its menu: there is no window or Dock icon to come back to.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows v: Bool) -> Bool { if welcome == nil { DispatchQueue.main.async { [weak self] in self?.item.button?.performClick(nil) } } else { welcome?.show() }; return false }
    /// Two copies would mean two cats: the newest one stays.
    func replaceOthers() {
        guard let id = Bundle.main.bundleIdentifier else { return }; let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != getpid() }; others.forEach { $0.terminate() }
        let end = Date() + 2; while Date() < end, others.contains(where: { !$0.isTerminated }) { RunLoop.main.run(until: Date() + 0.05) }
    }
    var welcome: Welcome?
    func greet(installed: Bool) {
        let gone = { [weak self] in DispatchQueue.main.async { self?.welcome = nil } }
        if !installed { // opened straight from the disk image or Downloads
            welcome = Welcome(title: "Move Cat Cursor to Applications", text: "Drag Cat Cursor into your Applications folder, then open it from there. That way it can start with your Mac.", choices: [.init(title: "Quit") { NSApp.terminate(nil) }, .init(title: "Use It Here") {}], done: gone)
        } else {
            let seen = { [weak self] in self?.store.set(true, forKey: "welcomed"); gone() }, text = "Click the cat at the top right of your screen to change its size, clothes, colors and sounds. It needs no permissions. ⌘⇧↑ and ⌘⇧↓ make the cat bigger and smaller."
            if SMAppService.mainApp.status == .enabled { welcome = Welcome(title: "Cat Cursor is in your menu bar", text: text + "\n\nIt already starts when you log in.", choices: [.init(title: "Got It") {}], done: seen) }
            else { welcome = Welcome(title: "Cat Cursor is in your menu bar", text: text + "\n\nShould it start by itself when you log in?", choices: [.init(title: "Start at Login") { [weak self] in self?.login() }, .init(title: "Not Now") {}], done: seen) }
        }
        welcome?.show()
    }
    func applicationWillTerminate(_ n: Notification) { pointer.show(); tuning.restore() }

    func config() {
        let s = win.screen ?? NSScreen.main, top = s.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 0
        stage.config(.init(size: size / 100, look: Look(store), yarn: on("yarn"), sound: on("sound") && on("show"), smooth: on("smooth"), spot: on("spot") && on("hide"), top: top)); wake()
    }
    /// Puts everything back in place: after a change, waking up, or plugging in a screen.
    @objc func refresh() {
        if on("show") {
            place(NSEvent.mouseLocation, force: true); win.orderFrontRegardless()
            if link == nil { link = glass.displayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common) }
            if guardian == nil { guardian = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.check() }; guardian!.tolerance = 0.2; RunLoop.main.add(guardian!, forMode: .common) } // another app may have shown the pointer again
        } else { stage.appear(false); link?.invalidate(); link = nil; guardian?.invalidate(); guardian = nil; nap?.invalidate(); nap = nil; win.orderOut(nil); win.ignoresMouseEvents = true; pointer.show() }
        tune(); config(); if on("show") { stage.appear(false); hidingAt = -1; look() }
    }
    func place(_ p: NSPoint, force: Bool = false) {
        guard let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) ?? win.screen ?? NSScreen.main, force || win.frame != s.frame else { return }
        if win.frame != s.frame { win.setFrame(s.frame, display: true); sent.x = -1e6 }
        CATransaction.begin(); CATransaction.setDisableActions(true); stage.root.frame = NSRect(origin: .zero, size: s.frame.size); CATransaction.commit(); stage.layout(s.frame.width, s.frame.height, min(s.backingScaleFactor, 2)); if !force { config() }
    }
    func local(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x - win.frame.minX, y: win.frame.maxY - p.y) }

    // MARK: cat or pointer: never both, never neither
    var looks = 0, away = false, over = false, hidingAt = -1.0, arrowAt = -1.0, failed = false
    /// The cat stands in for the arrow, and has poses for links, resizing and grabbing. Any other pointer (typing, waiting) shows as the Mac draws it.
    func look() {
        guard on("show"), env["CATCURSOR_FAKE"] == nil else { if on("show") { stage.appear(!away) }; return }
        let s = pointer.shape, a = s != nil && (s == .arrow || on("shapes")); if a, let s { stage.take(shape: s) }; if !a { arrowAt = -1 } else if arrowAt < 0 { arrowAt = up; wake() }
        let want = a && !over && (stage.here || up - arrowAt > 0.04); if a && !want && !over { wake() } // an arrow that only flashes by does not bring the cat out
        if !on("hide") { pointer.show(); stage.appear(want); return }
        guard want else { pointer.show(); hidingAt = -1; failed = false; stage.appear(false); return }
        pointer.hide(); if hidingAt < 0 { hidingAt = up }
        // If something keeps the Mac's pointer on screen all the same, the cat steps aside until that is over.
        if !pointer.isVisible { hidingAt = up; failed = false } else if up - hidingAt > 0.15 { failed = true }
        stage.appear(!failed)
    }
    func check() { // now and then, also while nothing moves
        looks += 1; if looks % 4 == 0 || over || up - lastWake < 0.6 { let c = covered(); if c != over { over = c; wake() } }
        let was = stage.here; look(); if was != stage.here || env["CATCURSOR_FAKE"] == nil && NSEvent.mouseLocation != sent || IsSecureEventInputEnabled() { wake() } // while a password is typed, macOS may keep the events to itself
    }
    /// True if some window lies over the cat where the pointer is. Then the Mac's own pointer has to do the job.
    func covered() -> Bool {
        let p = NSEvent.mouseLocation, q = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
        let above = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow], CGWindowID(win.windowNumber)) as? [[String: Any]] ?? []
        return above.contains { w in
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), (w[kCGWindowAlpha as String] as? Double ?? 1) > 0, (w[kCGWindowOwnerPID as String] as? Int32) != getpid() else { return false }
            return r.contains(q) && (w[kCGWindowLayer as String] as? Int ?? 0) < Int(CGWindowLevelForKey(.cursorWindow))
        }
    }

    // MARK: events and frames
    func take(_ e: NSEvent) {
        guard link != nil, env["CATCURSOR_FAKE"] == nil else { return }
        let q = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? NSEvent.mouseLocation, t = min(e.timestamp, up); place(q); let p = local(q)
        switch e.type {
        case .leftMouseDown: look(); stage.down(p, e.modifierFlags.contains(.control) ? .right : .left, t)
        case .rightMouseDown: stage.down(p, .right, t)
        case .otherMouseDown: stage.down(p, .both, t)
        case .leftMouseUp: stage.up(t)
        case .scrollWheel: let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12; stage.scroll(-e.scrollingDeltaX * k, -e.scrollingDeltaY * k, t)
        default: stage.move(p, t); sent = q
        }
        wake()
    }
    /// The link to the screen runs only while something moves; in between a timer waits for the next slow frame, or nothing at all.
    var lastWake = 0.0, before = 0.0, beat = 0, hz: Float = 0
    func wake() { lastWake = up; nap?.invalidate(); nap = nil; if let l = link, l.isPaused { l.isPaused = false } }
    func menuWillOpen(_ m: NSMenu) { menuOpen = true; wake() }
    func menuDidClose(_ m: NSMenu) { menuOpen = false }
    @objc func tick() { step(); rest() }
    func step() {
        var q = NSEvent.mouseLocation; let t = up, busy = t - lastWake < 0.25
        if let f = env["CATCURSOR_FAKE"] { q = NSPoint(x: win.frame.midX, y: win.frame.midY); if f == "circle" { q.x += 350 * cos(t * 2.2); q.y += 250 * sin(t * 2.2); lastWake = t } }
        beat += 1; if beat % 15 == 0, busy { check() } else { look() }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        if q != sent { place(q); sent = q; stage.move(local(q), t) } // also while a menu is open, when no events arrive
        stage.point(local(q)); let w = stage.wait, dt = before == 0 ? 1.0 / 60 : min(t - before, 0.3)
        if w < .infinity, before == 0 || dt > w - 0.005 { stage.frame(max(dt, 0.001)); before = t } else if w == .infinity { before = 0 } // whatever comes next starts from its first frame
    }
    func rest() {
        let t = up, w = stage.wait, busy = t - lastWake < 0.25 || menuOpen; guard let l = link else { return }; if (busy || w < 0.05) && l.isPaused { l.isPaused = false }
        if busy || w < 0.02 { if hz != 60 { hz = 60; l.preferredFrameRateRange = .init(minimum: 60, maximum: 60, preferred: 60) }; return } // the click spot keeps up with the hand
        if w < 0.05 { if hz != 30 { hz = 30; l.preferredFrameRateRange = .init(minimum: 30, maximum: 30, preferred: 30) }; return }
        l.isPaused = true; nap?.invalidate(); nap = nil; if w == .infinity { stage.sound.quiet(); before = 0; return }
        nap = Timer(timeInterval: w, repeats: false) { [weak self] _ in self?.nap = nil; self?.step(); self?.rest() }; nap!.tolerance = w * 0.15; RunLoop.main.add(nap!, forMode: .common)
    }

    // MARK: menu
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func row(_ t: String, _ a: Selector?, _ v: Any? = nil, _ state: Bool = false, _ to: NSMenu? = nil) { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; i.representedObject = v; i.state = state ? .on : .off; (to ?? m).addItem(i) }
        row("Show Cat", #selector(flip), "show", on("show")); m.addItem(.separator())
        let s = NSMenuItem(); (s.view, slider) = panel(on("show") ? "Cat Size" : "Pointer Size", 30...300, store.double(forKey: sizeKey)) { [unowned self] v in store.set(v, forKey: sizeKey); tune(); config() }; m.addItem(s)
        let v = NSMenuItem(); (v.view, pace) = panel("Pointer Speed", 10...400, speed ?? tuning.ownPercent) { [unowned self] v in store.set(v, forKey: "speed"); tune() }; m.addItem(v)
        row("Reset Size and Speed", #selector(resetSize)); m.addItem(.separator())
        for (t, id) in [("House Cat", "fluffy"), ("Persian Cat", "persian"), ("Classic Black", "black"), ("Classic Orange", "orange")] { row(t, #selector(coat), id, cat == id) }; let dress = NSMenu(), worn = Look(store).wear; for q in Wear.looks { row(q.name, #selector(outfit), q.name, q.wear == worn, dress) }; let dr = NSMenuItem(title: "Dress Up", action: nil, keyEquivalent: ""); dr.submenu = dress; m.addItem(dr); row("Customize…", #selector(customize)); m.addItem(.separator())
        let sub = NSMenu(); sub.autoenablesItems = false; for (t, id) in moves { row(id == "drag" && !on("yarn") ? "Stretch" : t, #selector(act(_:)), id, false, sub) }
        let i = NSMenuItem(title: "Make the Cat…", action: nil, keyEquivalent: ""); i.submenu = sub; i.isEnabled = on("show"); m.addItem(i); m.addItem(.separator())
        row("Poses for Links, Resizing and Grabbing", #selector(flip), "shapes", on("shapes")); row("Click Spot", #selector(flip), "spot", on("spot")); row("Ball", #selector(flip), "yarn", on("yarn")); row("Sound", #selector(flip), "sound", on("sound")); row("Extra Smooth (Uses More Power)", #selector(flip), "smooth", on("smooth")); row("Hide the Mac's Pointer", #selector(flip), "hide", on("hide"))
        row("Resize with ⌘⇧↑ and ⌘⇧↓", #selector(flip), "keys", on("keys")); row("Start at Login", #selector(login), nil, SMAppService.mainApp.status == .enabled); m.addItem(.separator())
        let q = NSMenuItem(title: "Quit Cat Cursor", action: #selector(NSApplication.terminate), keyEquivalent: "q"); q.target = NSApp; m.addItem(q)
    }
    func panel(_ title: String, _ range: ClosedRange<Double>, _ value: Double, _ changed: @escaping (Double) -> Void) -> (NSView, Slider) {
        let v = NSView(frame: .init(x: 0, y: 0, width: 250, height: 46)), t = NSTextField(labelWithString: title), text = NSTextField(labelWithString: "\(Int(value)) %")
        t.font = .menuFont(ofSize: 0); t.frame = .init(x: 14, y: 26, width: 140, height: 17)
        text.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); text.textColor = .secondaryLabelColor; text.alignment = .right; text.frame = .init(x: 160, y: 26, width: 76, height: 17)
        let s = Slider(value, range, title) { text.stringValue = "\(Int($0)) %"; changed($0) }
        s.frame = .init(x: 14, y: 2, width: 222, height: 24); [t, text, s].forEach(v.addSubview); return (v, s)
    }
    @objc func resetSize() { store.set(100.0, forKey: sizeKey); store.removeObject(forKey: "speed"); tune(); config() }
    @objc func flip(_ i: NSMenuItem) { let k = i.representedObject as! String; store.set(!on(k), forKey: k); if k == "keys" { shortcuts.set(on(k)) } else { refresh() } }
    @objc func coat(_ i: NSMenuItem) { store.set(i.representedObject, forKey: "cat"); config(); custom?.reload() }
    @objc func outfit(_ i: NSMenuItem) { Wear.put(on: i.representedObject as! String, store); config(); custom?.reload() }
    @objc func customize() {
        if custom == nil { custom = Customize(store) { [weak self] in self?.config() }; custom?.closed = { [weak self] in DispatchQueue.main.async { self?.custom = nil } } }; custom?.show()
    }
    @objc func act(_ i: NSMenuItem) { stage.perform(i.representedObject as! String); wake() }
    @objc func login() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { let a = NSAlert(error: error); NSApp.activate(ignoringOtherApps: true); a.runModal() }
        if s.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
    func catIcon() -> NSImage { // a cat's head with whiskers; the menu bar gives it its colour
        let i = NSImage(size: .init(width: 22, height: 18), flipped: true) { _ in
            func q(_ x: CGFloat, _ y: CGFloat) -> NSPoint { .init(x: x, y: y) }; let p = NSBezierPath()
            p.move(to: q(5.6, 1.6)); p.curve(to: q(9, 4.7), controlPoint1: q(6.4, 1.4), controlPoint2: q(8.2, 3.6)); p.curve(to: q(13, 4.7), controlPoint1: q(10.2, 4.3), controlPoint2: q(11.8, 4.3)); p.curve(to: q(16.4, 1.6), controlPoint1: q(13.8, 3.6), controlPoint2: q(15.6, 1.4))
            p.curve(to: q(17.3, 9.8), controlPoint1: q(17.2, 1.8), controlPoint2: q(17.5, 7)); p.curve(to: q(11, 16.4), controlPoint1: q(17.1, 13.8), controlPoint2: q(14.4, 16.4)); p.curve(to: q(4.7, 9.8), controlPoint1: q(7.6, 16.4), controlPoint2: q(4.9, 13.8)); p.curve(to: q(5.6, 1.6), controlPoint1: q(4.5, 7), controlPoint2: q(4.8, 1.8)); p.close(); NSColor.black.setFill(); p.fill()
            let w = NSBezierPath(); w.lineWidth = 0.9; w.lineCapStyle = .round; for s in [CGFloat(-1), 1] { for (a, b) in [(CGFloat(10.3), CGFloat(9.3)), (12.2, 12.8)] { w.move(to: q(11 + s * 7.2, a)); w.line(to: q(11 + s * 10.2, b)) } }; NSColor.black.setStroke(); w.stroke()
            let c = NSGraphicsContext.current!; c.compositingOperation = .destinationOut // eyes and nose are holes
            for s in [CGFloat(-1), 1] { NSBezierPath(ovalIn: .init(x: 11 + s * 2.9 - 1.25, y: 7.6, width: 2.5, height: 3)).fill() }; let n = NSBezierPath(); n.move(to: q(10.1, 11.9)); n.line(to: q(11.9, 11.9)); n.line(to: q(11, 12.9)); n.close(); n.fill(); return true
        }
        i.isTemplate = true; return i
    }

    func dragTest(_ size: Bool, _ from: Double, _ to: Double, _ d: String) {
        func say(_ m: String) { let u = d + "/drag.txt", old = (try? String(contentsOfFile: u, encoding: .utf8)) ?? ""; try? (old + m + "\n").write(toFile: u, atomically: true, encoding: .utf8) }
        let t = Timer(timeInterval: 0.35, repeats: false) { [self] _ in
            guard let s = size ? slider : pace, let w = s.window else { say("no window"); item.menu?.cancelTrackingWithoutAnimation(); return }
            func at(_ v: Double) -> NSPoint { return s.convert(NSPoint(x: s.x(v), y: s.bounds.midY), to: nil) }
            func ev(_ k: NSEvent.EventType, _ p: NSPoint) -> NSEvent { NSEvent.mouseEvent(with: k, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
            let before = s.value, hit = w.contentView?.hitTest(w.contentView!.convert(at(from), from: nil))
            w.sendEvent(ev(.leftMouseDown, at(from))); for i in 1...4 { w.sendEvent(ev(.leftMouseDragged, at(from + (to - from) * Double(i) / 4))) }; w.sendEvent(ev(.leftMouseUp, at(to)))
            say("knob \(before) -> \(s.value) wanted \(to), saved \(store.double(forKey: sizeKey)), under the mouse: \(hit.map { String(describing: type(of: $0)) } ?? "nothing"), cat window takes clicks: \(!win.ignoresMouseEvents), level \(w.level.rawValue)")
            item.menu?.cancelTrackingWithoutAnimation()
        }
        RunLoop.main.add(t, forMode: .common); DispatchQueue.main.async { [self] in item.button?.performClick(nil) }
    }

    // MARK: checks. Only when started with CATCURSOR_DEBUG=<folder>: writes what the cat is doing, and a picture, to that folder.
    func picture(_ f: String, small: Bool = false, of w0: NSWindow? = nil) {
        typealias Shot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>? // our own window needs no permission
        guard let f0 = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let i = unsafeBitCast(f0, to: Shot.self)(small ? CGRect(x: win.frame.midX - 110, y: win.frame.midY - 130, width: 220, height: 220) : .null, 8, UInt32((w0 ?? win).windowNumber), 1)?.takeRetainedValue() else { return }
        let w = i.width, h = i.height; guard let o = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let r = CGRect(x: 0, y: 0, width: w, height: h); o.setFillColor(rgb(0x7AA7D8)); o.fill(r); o.draw(i, in: r); if let m = o.makeImage() { try? NSBitmapImageRep(cgImage: m).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: f)) }
    }
    func trace(_ d: String) { // every change of pointer and cat, with the time
        var last = "", out = "", both = 0, n = 0; let t0 = up
        Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { [self] _ in
            wake(); n += 1; if pointer.isVisible && stage.there >= 1 && stage.here { both += 1 }
            let l = "arrow=\(pointer.isArrow) covered=\(over) macPointer=\(pointer.isVisible) cat=\(stage.here) there=\(stage.there == 0 ? "0" : stage.there == 1 ? "1" : "~")"; if l != last { last = l; out += String(format: "%.2f ", up - t0) + l + "\n" }
            if n % 50 == 0 { try? (out + "samples \(n), both on screen in \(both)\n").write(toFile: d + "/trace.txt", atomically: true, encoding: .utf8) }
        }
    }
    func debug() {
        guard let d = env["CATCURSOR_DEBUG"] else { return }; let steps = (env["CATCURSOR_STEPS"] ?? "").split(separator: ",").map(String.init); var i = 0
        menuNeedsUpdate(item.menu!); try? item.menu!.items.map { "\($0.state == .on ? "[x]" : "[ ]") \($0.isSeparatorItem ? "---" : $0.title)" }.joined(separator: "\n").write(toFile: d + "/menu.txt", atomically: true, encoding: .utf8)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] _ in
            let n = i; i += 1; let s = n < steps.count ? steps[n] : "-"
            if let c = ["S": slider, "V": pace][String(s.prefix(1))] { c?.set(Double(s.dropFirst())!) } else if s.hasPrefix("D") || s.hasPrefix("P") { let q = s.dropFirst().split(separator: ":").map { Double($0)! }; dragTest(s.hasPrefix("D"), q[0], q[1], d) } else if s == "RESET" { resetSize() } else if s.hasPrefix("+") { store.set(!on(String(s.dropFirst())), forKey: String(s.dropFirst())); refresh() } else if s == "GO" || s == "BACK" { away = s == "GO"; wake(); for k in 0..<10 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02 + Double(k) * 0.04) { [self] in picture(d + "/\(s)\(k).png", small: true) } } } else if s.hasPrefix("HELLO") { greet(installed: s != "HELLO0"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in if let w = welcome?.win { picture(d + "/\(s).png", of: w) } } }
            else if s.hasPrefix("BUTTON") { welcome?.buttons[Int(s.dropFirst(6))!].performClick(nil) } else if s == "LOGIN" { login() } else if s.hasPrefix("CUSTOM") { customize(); if let n = Int(s.dropFirst(6)) { custom?.open(n / 10, n % 10) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in if let w = custom?.win { picture(d + "/\(s).png", of: w) } } } else if s == "MORE" || s == "LESS" { resize(by: s == "MORE" ? 10 : -10) } else if s.hasPrefix("ACT") { custom?.move(Int(s.dropFirst(3))!); DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [self] in if let w = custom?.win { picture(d + "/\(n)\(s).png", of: w) } } } else if s == "KNOCK" { stage.perform("hard"); wake() } else if s.hasPrefix("WEAR:") { Wear.put(on: String(s.dropFirst(5)), store); config() } else if s.hasPrefix("CAT:") { store.set(String(s.dropFirst(4)), forKey: "cat"); config() } else if s.hasPrefix("KIND") { stage.take(shape: [.arrow, .link, .openHand, .closedHand, .across, .upDown, .slope(.pi / 4), .slope(-.pi / 4)][Int(s.dropFirst(4))!]); wake() } else if s == "TRACE" { trace(d) } else if s == "REVEAL" { for k in 0..<70 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.08) { CGDisplayShowCursor(CGMainDisplayID()) } } } else if s != "-" { stage.perform(s); wake() }
            guard n <= steps.count || env["CATCURSOR_QUIET"] != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                let line = "\(n) \(s) \(sizeKey)=\(store.double(forKey: sizeKey)) pointerScale=\(tuning.scale) speeds=\(tuning.speeds) arrow=\(pointer.isArrow) visible=\(pointer.isVisible) covered=\(covered()) paused=\(link?.isPaused ?? true) login=\(SMAppService.mainApp.status == .enabled) welcomed=\(on("welcomed")) window=\(welcome != nil) gpu=\(stage.gpu) \(stage.info)\n"
                let u = URL(fileURLWithPath: d + "/log.txt"); if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!) } else { try? line.write(to: u, atomically: true, encoding: .utf8) }
                if env["CATCURSOR_QUIET"] == nil { picture(d + "/\(n).png") }
            }
        }
    }
}

let app = NSApplication.shared, delegate = App()
app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
