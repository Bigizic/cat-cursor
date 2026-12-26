import AppKit
import Carbon.HIToolbox

/// ⌘⇧↑ and ⌘⇧↓, heard in every app. The system passes on only these two, so no permission is needed. Holding them down keeps going.
final class Shortcuts {
    var pressed: ((Bool) -> Void)?; private var keys: [EventHotKeyRef] = [], handler: EventHandlerRef?, again: Timer?
    func set(_ on: Bool) {
        keys.forEach { UnregisterEventHotKey($0) }; keys = []; again?.invalidate(); again = nil; guard on else { return }
        if handler == nil {
            let t = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            InstallEventHandler(GetApplicationEventTarget(), { _, e, me in
                var id = EventHotKeyID(); GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                Unmanaged<Shortcuts>.fromOpaque(me!).takeUnretainedValue().key(id.id == 1, GetEventKind(e) == UInt32(kEventHotKeyPressed)); return noErr
            }, 2, t, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        for (n, k) in [(1, kVK_UpArrow), (2, kVK_DownArrow)] { var r: EventHotKeyRef?; if RegisterEventHotKey(UInt32(k), UInt32(cmdKey | shiftKey), EventHotKeyID(signature: 0x43415443, id: UInt32(n)), GetApplicationEventTarget(), 0, &r) == noErr, let r { keys.append(r) } }
    }
    private func key(_ up: Bool, _ down: Bool) {
        again?.invalidate(); again = nil; guard down else { return }; pressed?(up); let t = Timer(fire: Date() + 0.35, interval: 0.09, repeats: true) { [weak self] _ in self?.pressed?(up) }; again = t; RunLoop.main.add(t, forMode: .common)
    }
}

/// A round colour to pick.
final class Dot: NSButton {
    let color: NSColor?; var picked = false { didSet { needsDisplay = true } }
    init(_ c: NSColor?, _ name: String) { color = c; super.init(frame: .zero); isBordered = false; title = ""; toolTip = name; setAccessibilityLabel(name); translatesAutoresizingMaskIntoConstraints = false; widthAnchor.constraint(equalToConstant: 30).isActive = true; heightAnchor.constraint(equalToConstant: 30).isActive = true }
    required init?(coder: NSCoder) { nil }
    override func draw(_ r: NSRect) {
        let o = NSBezierPath(ovalIn: bounds.insetBy(dx: 5, dy: 5)); (color ?? .gray).setFill(); o.fill(); NSColor.labelColor.withAlphaComponent(0.25).setStroke(); o.lineWidth = 1; o.stroke()
        if picked { NSColor.controlAccentColor.setStroke(); let q = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2)); q.lineWidth = 2.5; q.stroke() }
    }
}

/// A picture to pick: an outfit or something to wear.
final class Tile: NSButton {
    let id: String; var picked = false { didSet { needsDisplay = true } }; private let name: String, dark: Bool
    init(_ i: String, _ n: String, dark d: Bool) { id = i; name = n; dark = d; super.init(frame: .zero); isBordered = false; title = ""; setAccessibilityLabel(n); toolTip = n }
    required init?(coder: NSCoder) { nil }
    override func draw(_ r: NSRect) {
        let b = bounds.insetBy(dx: 2, dy: 2), p = NSBezierPath(roundedRect: b, xRadius: 10, yRadius: 10); (picked ? NSColor.controlAccentColor.withAlphaComponent(0.18) : NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.12 : 0.05)).setFill(); p.fill(); if picked { NSColor.controlAccentColor.setStroke(); p.lineWidth = 2; p.stroke() }
        let w = min(b.width, b.height - 18); image?.draw(in: NSRect(x: b.midX - w / 2, y: isFlipped ? b.minY + 1 : b.minY + 17, width: w, height: w), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let s = NSMutableParagraphStyle(); s.alignment = .center; s.lineBreakMode = .byTruncatingTail; (name as NSString).draw(in: NSRect(x: b.minX + 3, y: isFlipped ? b.maxY - 18 : b.minY + 3, width: b.width - 6, height: 15), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: s])
    }
}
final class Page: NSView { override var isFlipped: Bool { true } }

/// The window where a cat gets its colours, border and clothes. Every change shows at once, here and at the pointer.
final class Customize: NSObject, NSWindowDelegate {
    let win: NSWindow; var closed: (() -> Void)?
    private let store: UserDefaults, changed: () -> Void, painter = Painter(), stills = Painter(), view = NSView(), page = Page(), tabs = NSSegmentedControl(labels: ["Outfits", "Clothes", "Cat", "Border"], trackingMode: .selectOne, target: nil, action: nil), kind = NSPopUpButton(), doing = NSSegmentedControl(labels: ["Sit", "Walk", "Dizzy"], trackingMode: .selectOne, target: nil, action: nil)
    private var link: CADisplayLink?, t0 = 0.0, last = 0.0, dots: [(key: String, dot: Dot, hex: UInt32)] = [], wells: [String: NSColorWell] = [:], slot = 0, turn = 0.0
    private static let furs: [(String, UInt32)] = [("Black", 0x111012), ("Grey", 0x6F757E), ("White", 0xF4F1EC), ("Cream", 0xE8C99B), ("Ginger", 0xD9782D), ("Brown", 0x6B4329)], irises: [(String, UInt32)] = [("Gold", 0xE8A92C), ("Green", 0x6FBF3F), ("Blue", 0x3D8FF2), ("Copper", 0xC8611E), ("Aqua", 0x35C4C0), ("Violet", 0x9A6BE0)]
    private static let lines: [(String, UInt32)] = [("White", 0xF6F6F3), ("Black", 0x111012), ("Pink", 0xFF7DB8), ("Gold", 0xFFC93C), ("Blue", 0x4DA3FF), ("Green", 0x5AD07A)], cloths: [(String, UInt32)] = [("Red", 0xC8202B), ("Pink", 0xF2559A), ("Gold", 0xF0B429), ("Green", 0x2E9E4F), ("Blue", 0x2F6FD0), ("Black", 0x1B1B20)]
    private var cat: String { store.string(forKey: "cat") ?? "fluffy" }
    private var furry: Bool { cat == "fluffy" || cat == "persian" }
    init(_ s: UserDefaults, _ c: @escaping () -> Void) {
        store = s; changed = c; win = NSWindow(contentRect: .init(x: 0, y: 0, width: 780, height: 520), styleMask: [.titled, .closable], backing: .buffered, defer: false); super.init()
        win.title = "Customize Your Cat"; win.isReleasedWhenClosed = false; win.delegate = self; let c = Page(frame: .init(x: 0, y: 0, width: 780, height: 520)); win.contentView = c
        for (_, n) in Look.cats { kind.addItem(withTitle: n) }; kind.target = self; kind.action = #selector(swap); kind.frame = .init(x: 18, y: 16, width: 304, height: 26); kind.setAccessibilityLabel("Cat"); c.addSubview(kind)
        view.frame = .init(x: 20, y: 54, width: 300, height: 380); view.wantsLayer = true; view.layer!.cornerRadius = 14; view.layer!.masksToBounds = true; let dark = CALayer(); dark.backgroundColor = rgb(0x23262C); dark.frame = CGRect(x: 150, y: 0, width: 150, height: 380); view.layer!.backgroundColor = rgb(0xEDE9E0); for l in [dark, painter.cat.layer, painter.fx.layer] { view.layer!.addSublayer(l) }; painter.cat.layer.isHidden = false; c.addSubview(view)
        doing.selectedSegment = 0; doing.target = self; doing.action = #selector(act); doing.frame = .init(x: 18, y: 444, width: 304, height: 26); c.addSubview(doing)
        let r = NSButton(title: "Reset This Cat", target: self, action: #selector(clear)); r.frame = .init(x: 15, y: 478, width: 130, height: 30); c.addSubview(r)
        tabs.selectedSegment = 0; tabs.target = self; tabs.action = #selector(flip); tabs.frame = .init(x: 340, y: 16, width: 422, height: 26); c.addSubview(tabs); page.frame = .init(x: 340, y: 54, width: 424, height: 416); c.addSubview(page)
        let d = NSButton(title: "Done", target: self, action: #selector(close)); d.keyEquivalent = "\r"; d.frame = .init(x: 676, y: 478, width: 90, height: 30); c.addSubview(d); reload()
    }
    func show() { NSApp.activate(ignoringOtherApps: true); if !win.isVisible { win.center() }; win.makeKeyAndOrderFront(nil); if link == nil { t0 = CACurrentMediaTime(); last = t0; link = view.displayLink(target: self, selector: #selector(tick)); link!.preferredFrameRateRange = .init(minimum: 30, maximum: 30, preferred: 30); link!.add(to: .main, forMode: .common) } }
    func windowWillClose(_ n: Notification) { link?.invalidate(); link = nil; if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.close() }; closed?() }

    // MARK: pages
    /// Lays out the page of the moment with what is saved.
    func reload() {
        painter.look = Look(store); kind.selectItem(at: Look.cats.firstIndex { $0.0 == cat } ?? 0); page.subviews.forEach { $0.removeFromSuperview() }; dots = []; wells = [:]
        switch tabs.selectedSegment { case 0: outfits(); case 1: clothes(); case 2: colours(); default: border() }
    }
    func open(_ tab: Int, _ s: Int = 0) { tabs.selectedSegment = tab; slot = s; reload() }
    func move(_ n: Int) { doing.selectedSegment = n; act() }
    private func label(_ t: String, _ y: Double, _ x: Double = 2, bold: Bool = true) { let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: 13, weight: bold ? .semibold : .regular); if !bold { l.textColor = .secondaryLabelColor }; l.sizeToFit(); l.setFrameOrigin(.init(x: x, y: y)); page.addSubview(l) }
    private func note(_ t: String, _ y: Double) { let l = NSTextField(wrappingLabelWithString: t); l.font = .systemFont(ofSize: 12); l.textColor = .secondaryLabelColor; l.frame = .init(x: 2, y: y, width: 416, height: 34); page.addSubview(l) }
    /// Six colours and a well for any other. Nothing is marked while the thing has its own colour.
    private func colors(_ key: String, _ title: String, _ l: [(String, UInt32)], _ now: UInt32?, _ y: Double, own: Bool = false) {
        label(title, y); var x = 0.0; for (n, h) in l { let d = Dot(NSColor(cgColor: rgb(h)), n); d.translatesAutoresizingMaskIntoConstraints = true; d.frame = .init(x: x, y: y + 22, width: 30, height: 30); d.target = self; d.action = #selector(pick); d.picked = h == now; page.addSubview(d); dots.append((key, d, h)); x += 38 }
        let w = NSColorWell(style: .minimal); w.frame = .init(x: x + 4, y: y + 24, width: 44, height: 26); w.color = NSColor(cgColor: rgb(now ?? l[0].1))!; w.target = self; w.action = #selector(well); w.toolTip = "Any color"; w.setAccessibilityLabel("\(title): any color"); page.addSubview(w); wells[key] = w
        if own { let b = NSButton(title: "Original Color", target: self, action: #selector(original)); b.identifier = .init(key); b.controlSize = .small; b.font = .systemFont(ofSize: 11); b.frame = .init(x: x + 58, y: y + 24, width: 120, height: 26); page.addSubview(b) }
    }
    private func slide(_ key: String, _ title: String, _ r: ClosedRange<Double>, _ y: Double) {
        label(title, y); let v = store.object(forKey: "\(key).\(cat)") as? Double ?? 100, t = NSTextField(labelWithString: "\(Int(v)) %"); t.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); t.textColor = .secondaryLabelColor; t.alignment = .right; t.frame = .init(x: 336, y: y, width: 80, height: 17); page.addSubview(t)
        let s = Slider(v, r, title) { [weak self] v in guard let self else { return }; t.stringValue = "\(Int(v)) %"; self.save("\(key).\(self.cat)", v) }; s.frame = .init(x: 0, y: y + 22, width: 418, height: 24); page.addSubview(s)
    }
    private func tiles(_ l: [(id: String, name: String, look: Look, on: Bool)], _ y: Double, _ close: (half: Double, x: Double, y: Double), _ cols: Int, _ h: Double) {
        var p = Clip.sit.pose(0.2); p.root.yaw = -0.35; let w = 424.0 / Double(cols), k = furry ? 1.0 : 1.25, up = furry ? 0.0 : 5.0, left = furry || cols == 4 ? 0.0 : -5.0
        for (i, t) in l.enumerated() { let b = Tile(t.id, t.name, dark: false); if let c = stills.still(t.look, p, pixels: 190, half: close.half * k, offset: (close.x + left, close.y + up)) { b.image = NSImage(cgImage: c, size: .init(width: 95, height: 95)) }; b.picked = t.on; b.target = self; b.action = #selector(choose); b.frame = .init(x: Double(i % cols) * w, y: y + Double(i / cols) * h, width: w, height: h); page.addSubview(b) }
    }
    private func outfits() { let now = Look(store); tiles(Wear.looks.map { q in var l = now; l.wear = q.wear; return ("look:" + q.name, q.name, l, now.wear == q.wear) }, 0, (54, -11, 31), 4, 104) }
    private func clothes() {
        let s = NSSegmentedControl(labels: Wear.slots.map(\.title), trackingMode: .selectOne, target: self, action: #selector(turnTo)); s.selectedSegment = slot; s.frame = .init(x: 0, y: 0, width: 420, height: 24); page.addSubview(s); let q = Wear.slots[slot], now = Look(store); let near: [(Double, Double, Double)] = [(34, 2, 62), (26, 2, 60), (36, 0, 45), (46, 0, 36), (58, -2, 38)]
        tiles(q.items.map { i in var l = now; l.wear = Wear(); l.wear[q.id] = i.id; l.wear.colors = now.wear.colors; return ("wear:" + i.id, i.name, l, now.wear[q.id] == i.id) }, 32, near[slot], 5, q.items.count > 10 ? 98 : 108)
        if now.wear[q.id] != "none" { colors("wearcolor.\(q.id)", "Color", Customize.cloths, now.wear.colors[q.id], 352, own: true) }
    }
    private func colours() {
        let own = Look.own(cat); func hex(_ k: String) -> UInt32? { (store.object(forKey: "\(k).\(cat)") as? Int).map { UInt32($0) } }
        colors("fur.\(cat)", "Fur", Customize.furs, hex("fur") ?? own.fur, 4); colors("eyes.\(cat)", "Eyes", Customize.irises, hex("eyes") ?? own.eyes, 78); if furry { slide("fluff", "Fluffiness", 0...200, 152) }
    }
    private func border() {
        let l = Look(store); label("Border", 4); let s = NSSegmentedControl(labels: ["None", "Line", "Glow"], trackingMode: .selectOne, target: self, action: #selector(style)); s.selectedSegment = l.border.style; s.frame = .init(x: 0, y: 26, width: 300, height: 24); page.addSubview(s)
        if l.border.style != 0 { colors("linecolor.\(cat)", "Border Color", Customize.lines, l.border.color, 70, own: true); slide("linesize", "Thickness", 20...200, 144) }
        label("When the cat gets dizzy, show", 214); let d = NSSegmentedControl(labels: ["Stars", "Birds", "Both"], trackingMode: .selectOne, target: self, action: #selector(dizzy)); d.selectedSegment = ["stars", "birds", "both"].firstIndex(of: l.dizzy) ?? 2; d.frame = .init(x: 0, y: 236, width: 300, height: 24); page.addSubview(d); note("Shake the pointer hard, or click seven times quickly, to knock the cat over.", 268)
    }

    // MARK: changes
    private func save(_ k: String, _ v: Any?) { if let v { store.set(v, forKey: k) } else { store.removeObject(forKey: k) }; painter.look = Look(store); changed() }
    @objc private func swap() { store.set(Look.cats[kind.indexOfSelectedItem].0, forKey: "cat"); reload(); changed() }
    @objc private func flip() { reload() }
    @objc private func turnTo(_ s: NSSegmentedControl) { slot = s.selectedSegment; reload() }
    @objc private func style(_ s: NSSegmentedControl) { save("line.\(cat)", s.selectedSegment); reload() }
    @objc private func dizzy(_ s: NSSegmentedControl) { save("dizzy", ["stars", "birds", "both"][s.selectedSegment]); doing.selectedSegment = 2; act() }
    @objc private func act() { t0 = CACurrentMediaTime() }
    @objc private func choose(_ t: Tile) { let v = t.id.split(separator: ":").map(String.init)[1]; if t.id.hasPrefix("look:") { Wear.put(on: v, store); painter.look = Look(store); changed() } else { let id = Wear.slots[slot].id; store.removeObject(forKey: "wearcolor.\(id)"); save("wear.\(id)", v) }; reload() }
    @objc func pick(_ d: Dot) { guard let e = dots.first(where: { $0.dot === d }) else { return }; save(e.key, Int(e.hex)); reload() }
    @objc private func original(_ b: NSButton) { save(b.identifier!.rawValue, nil); reload() }
    @objc private func well(_ w: NSColorWell) { guard let k = wells.first(where: { $0.value === w })?.key, let c = w.color.usingColorSpace(.sRGB) else { return }; func b(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }; let h = b(c.redComponent) << 16 | b(c.greenComponent) << 8 | b(c.blueComponent); save(k, h); for d in dots where d.key == k { d.dot.picked = Int(d.hex) == h } }
    @objc private func clear() { for k in ["fur", "eyes", "fluff", "line", "linecolor", "linesize"] { store.removeObject(forKey: "\(k).\(cat)") }; Wear.put(on: "Nothing", store); reload(); changed() }
    @objc private func close() { win.close() }
    @objc private func tick() {
        let t = CACurrentMediaTime(), dt = min(t - last, 0.1), u = t - t0; last = t; var p: Pose; switch doing.selectedSegment { case 1: p = Clip.walk.pose(frac(u / 0.9)); turn += dt * 0.7; p.root.yaw += turn - 0.7; case 2: p = Clip.spinFall.pose(min(0.80, frac(u / 5.2) * 1.45)); turn = 0; default: p = Clip.sit.pose(frac(u / 4)); p.root.yaw = -0.35; turn = 0 }
        let s = furry ? 2.15 : 1.8; painter.draw(p, x: 142, y: 268, s: s, box: CGRect(x: -40, y: 0, width: 380, height: 380), density: win.backingScaleFactor, H: 380, dt: dt, hang: .zero, calm: false, view: CGRect(x: 0, y: 0, width: 300, height: 380))
    }
}
extension Wear {
    /// Puts on a whole outfit.
    static func put(on name: String, _ s: UserDefaults) { let w = looks.first { $0.name == name }?.wear ?? Wear(); for (id, _, _) in slots { s.set(w[id], forKey: "wear.\(id)"); if let c = w.colors[id] { s.set(Int(c), forKey: "wearcolor.\(id)") } else { s.removeObject(forKey: "wearcolor.\(id)") } } }
}
