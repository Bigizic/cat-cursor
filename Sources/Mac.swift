import AppKit
import CoreAudio
import AudioToolbox
import IOKit.hidsystem

// MARK: - The Mac's own pointer
/// Hides the pointer everywhere, not only over our own windows. macOS brings it back by itself when this app quits.
final class Pointer {
    private typealias Conn = @convention(c) () -> Int32
    private typealias SetProp = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private typealias Visible = @convention(c) () -> Int32
    private var hidden = false, tried = 0.0
    private let visible: Visible?, seed: Visible?
    private let prop: (() -> Void)?
    init() {
        let h = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        if let c = dlsym(h, "_CGSDefaultConnection") ?? dlsym(h, "CGSMainConnectionID"), let s = dlsym(h, "CGSSetConnectionProperty") {
            let id = unsafeBitCast(c, to: Conn.self)(), set = unsafeBitCast(s, to: SetProp.self); prop = { _ = set(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue) }
        } else { prop = nil }
        visible = dlsym(h, "CGCursorIsVisible").map { unsafeBitCast($0, to: Visible.self) }; seed = dlsym(h, "CGSCurrentCursorSeed").map { unsafeBitCast($0, to: Visible.self) }; prop?()
    }
    var isVisible: Bool { (visible?() ?? 0) != 0 }
    /// Another app or the Dock can bring the pointer back at any time. Then it is hidden afresh; the hides never pile up, so there is no limit to how often.
    func hide() {
        let now = ProcessInfo.processInfo.systemUptime
        if !hidden { CGDisplayHideCursor(CGMainDisplayID()); hidden = true; tried = now }
        else if isVisible, now - tried > 0.05 { prop?(); CGDisplayShowCursor(CGMainDisplayID()); CGDisplayHideCursor(CGMainDisplayID()); tried = now }
    }
    func show() { if hidden { CGDisplayShowCursor(CGMainDisplayID()); hidden = false } }

    // What the pointer looks like right now, even while it is hidden
    private var seen: Int32 = -1, kind: Shape? = .arrow
    /// The pointers the cat knows a pose for, told apart by their picture.
    private lazy var known: [(Shape?, [Float], NSSize)] = {
        var l: [(Shape?, NSCursor)] = [(.arrow, .arrow), (nil, .operationNotAllowed), (nil, .dragCopy), (nil, .dragLink), (nil, .contextualMenu), (nil, .iBeam), (nil, .crosshair), (.link, .pointingHand), (.openHand, .openHand), (.closedHand, .closedHand), (.across, .resizeLeftRight), (.across, .resizeLeft), (.across, .resizeRight), (.upDown, .resizeUpDown), (.upDown, .resizeUp), (.upDown, .resizeDown)]
        let a = Double.pi / 4; for (s, n) in [(Shape.across, ["EastWest", "East", "West"]), (.upDown, ["NorthSouth", "North", "South"]), (.slope(a), ["NorthWestSouthEast", "NorthWest", "SouthEast"]), (.slope(-a), ["NorthEastSouthWest", "NorthEast", "SouthWest"])] { for m in n { let q = NSSelectorFromString("_windowResize\(m)Cursor"); if NSCursor.responds(to: q), let c = NSCursor.perform(q)?.takeUnretainedValue() as? NSCursor { l.append((s, c)) } } }
        return l.map { ($0.0, Pointer.look($0.1.image), $0.1.image.size) }
    }()
    private static func look(_ i: NSImage) -> [Float] {
        guard let g = i.cgImage(forProposedRect: nil, context: nil, hints: nil), let c = CGContext(data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        c.draw(g, in: CGRect(x: 0, y: 0, width: 24, height: 24)); let p = c.data!.assumingMemoryBound(to: UInt8.self); return (0..<2304).map { Float(p[$0]) / 255 }
    }
    /// Nil: a pointer the cat leaves to the Mac, such as the one for text.
    var shape: Shape? {
        if let n = seed?() { if n == seen { return kind }; seen = n }; guard let c = NSCursor.currentSystem else { return kind }
        let l = Pointer.look(c.image), a = NSCursor.arrow; var best: Float = 0.02, near = false; kind = nil; for k in known where k.1.count == l.count && abs(k.2.width - c.image.size.width) < 3 { let d = zip(k.1, l).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / 2304; if d < best { best = d; kind = k.0; near = true } }
        if !near, c.image.size == a.image.size && c.hotSpot == a.hotSpot { kind = .arrow } // an arrow in colours of the user's own
        return kind
    }
    var isArrow: Bool { shape == .arrow }
}

// MARK: - Size and speed of the Mac's own pointer
/// Changes last while the app runs. The values chosen in System Settings are never overwritten, and come back on quit.
final class Tuning {
    private typealias Conn = @convention(c) () -> Int32
    private typealias SetScale = @convention(c) (Int32, Float) -> Int32
    private typealias GetScale = @convention(c) (Int32, UnsafeMutablePointer<Float>) -> Int32
    private var id: Int32 = 0, setScale: SetScale?, getScale: GetScale?, io: io_connect_t = 0, sized = false, sped = false
    private let keys = [("HIDMouseAcceleration", "com.apple.mouse.scaling"), ("HIDTrackpadAcceleration", "com.apple.trackpad.scaling")]
    private var own: [Double] = [], ownScale: Float = 1
    init() {
        let h = UnsafeMutableRawPointer(bitPattern: -2)
        if let c = dlsym(h, "CGSMainConnectionID") { id = unsafeBitCast(c, to: Conn.self)() }
        setScale = dlsym(h, "CGSSetCursorScale").map { unsafeBitCast($0, to: SetScale.self) }; getScale = dlsym(h, "CGSGetCursorScale").map { unsafeBitCast($0, to: GetScale.self) }
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem")); IOServiceOpen(s, mach_task_self_, UInt32(kIOHIDParamConnectType), &io); IOObjectRelease(s)
        ownScale = (CFPreferencesCopyAppValue("mouseDriverCursorSize" as CFString, "com.apple.universalaccess" as CFString) as? NSNumber)?.floatValue ?? scale
        own = keys.map { (CFPreferencesCopyAppValue($0.1 as CFString, kCFPreferencesAnyApplication) as? NSNumber)?.doubleValue ?? speed($0.0) }
    }
    var scale: Float { var v: Float = 1; _ = getScale?(id, &v); return v }
    func speed(_ k: String) -> Double { var v = 1.0; IOHIDGetAccelerationWithKey(io, k as CFString, &v); return v }
    var speeds: [Double] { keys.map { speed($0.0) } }
    var ownPercent: Double { (max(own[0], own[1], 0) / 3 * 100).rounded() } // 100 % = the fastest setting Apple offers
    func size(_ percent: Double?) { // nil: as the Mac has it
        if let v = percent { _ = setScale?(id, ownScale * Float(v / 100)); sized = true } else if sized { _ = setScale?(id, ownScale); sized = false }
    }
    func speed(percent: Double?) {
        if percent == nil && !sped { return }
        for (i, k) in keys.enumerated() { IOHIDSetAccelerationWithKey(io, k.0 as CFString, percent.map { $0 / 100 * 3 } ?? own[i]) }
        sped = percent != nil
    }
    func restore() { size(nil); speed(percent: nil) }
}

// MARK: - The Mac's volume
final class Volume {
    var changed: ((Bool) -> Void)?
    private var device = AudioObjectID(0), last: Float = -1
    private func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
    private lazy var onLevel: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.check() }
    private let level = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
    init() {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in self?.follow() }
        follow()
    }
    private func read() -> Float {
        var v: Float = 0, n = UInt32(4), a = address(level, kAudioDevicePropertyScopeOutput)
        if AudioObjectGetPropertyData(device, &a, 0, nil, &n, &v) != noErr { return -1 }
        var m: UInt32 = 0; n = 4; a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &n, &m) == noErr && m != 0 ? 0 : v
    }
    private func follow() {
        for on in [false, true] {
            if on { var n = UInt32(4), a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal); AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &device) }
            guard device != 0 else { continue }
            for s in [level, kAudioDevicePropertyMute] {
                var a = address(s, kAudioDevicePropertyScopeOutput)
                if on { AudioObjectAddPropertyListenerBlock(device, &a, .main, onLevel) } else { AudioObjectRemovePropertyListenerBlock(device, &a, .main, onLevel) }
            }
        }
        last = read()
    }
    private func check() { let v = read(); if v >= 0, last >= 0, abs(v - last) > 0.001 { changed?(v > last) }; last = v }
}

// MARK: - The clear window the cat lives in
final class Overlay: NSPanel {
    init() {
        super.init(contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; ignoresMouseEvents = true; hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
        level = .init(Int(CGWindowLevelForKey(.cursorWindow)) - 1) // right under the real pointer: above menus, the Dock and password prompts
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
}

// MARK: - A slider for the menu
/// Drawn and tracked by hand: the system's slider can stop answering when a menu is closed and opened again.
final class Slider: NSView {
    let minValue: Double, maxValue: Double, changed: (Double) -> Void
    private(set) var value: Double
    private var poll: Timer?
    private let knob: CGFloat = 18
    init(_ value: Double, _ range: ClosedRange<Double>, _ title: String, _ changed: @escaping (Double) -> Void) {
        minValue = range.lowerBound; maxValue = range.upperBound; self.value = min(max(value, range.lowerBound), range.upperBound); self.changed = changed
        super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.slider); setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }
    func x(_ v: Double) -> CGFloat { knob / 2 + (bounds.width - knob) * CGFloat((v - minValue) / (maxValue - minValue)) }
    func set(_ v: Double) {
        let n = min(max((v / 5).rounded() * 5, minValue), maxValue); guard n != value else { return }
        value = n; needsDisplay = true; displayIfNeeded(); changed(n)
    }
    private func follow(_ p: NSPoint) { set(minValue + Double((convert(p, from: nil).x - knob / 2) / (bounds.width - knob)) * (maxValue - minValue)) }
    override func draw(_ r: NSRect) {
        let y = bounds.midY, k = x(value)
        NSColor.tertiaryLabelColor.setFill(); NSBezierPath(roundedRect: .init(x: 2, y: y - 2, width: bounds.width - 4, height: 4), xRadius: 2, yRadius: 2).fill()
        NSColor.controlAccentColor.setFill(); NSBezierPath(roundedRect: .init(x: 2, y: y - 2, width: max(4, k - 2), height: 4), xRadius: 2, yRadius: 2).fill()
        let c = NSBezierPath(ovalIn: .init(x: k - knob / 2 + 1, y: y - knob / 2 + 1, width: knob - 2, height: knob - 2)); NSColor.white.setFill(); c.fill(); NSColor.black.withAlphaComponent(0.25).setStroke(); c.lineWidth = 0.5; c.stroke()
    }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { // a click anywhere on the line works too
        follow(e.locationInWindow); poll?.invalidate()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in // follows the pointer even if the menu keeps the drag to itself
            guard let self, let w = self.window, NSEvent.pressedMouseButtons & 1 != 0 else { t.invalidate(); return }
            self.follow(w.mouseLocationOutsideOfEventStream)
        }
        poll = t; RunLoop.main.add(t, forMode: .common)
    }
    override func mouseDragged(with e: NSEvent) { follow(e.locationInWindow) }
    override func mouseUp(with e: NSEvent) { follow(e.locationInWindow); poll?.invalidate(); poll = nil }
    override func scrollWheel(with e: NSEvent) { let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY; if abs(d) >= 1 { set(value + (d > 0 ? 5 : -5)) } }
    override func accessibilityValue() -> Any? { value }
    override func accessibilityPerformIncrement() -> Bool { set(value + 5); return true }
    override func accessibilityPerformDecrement() -> Bool { set(value - 5); return true }
}

