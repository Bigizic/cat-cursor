import AppKit
import IOSurface

/// A picture on screen that is painted straight into memory the screen reads from.
final class Patch {
    let layer = CALayer(); private var pool: [(IOSurface, CGContext)] = [], w = 0, h = 0
    init() { layer.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "transform": NSNull(), "opacity": NSNull(), "hidden": NSNull(), "zPosition": NSNull()]; layer.isHidden = true }
    /// Paints `box` (points, y down); `at` is the spot in the box the layer hangs from, 0…1.
    func paint(_ box: CGRect, _ density: Double, _ H: Double, anchor: CGPoint, _ draw: (CGContext) -> Void) { if let s = render(box, density, draw) { show(s, box, density, H, anchor: anchor) } }
    /// Paints without showing.
    func render(_ box: CGRect, _ density: Double, _ draw: (CGContext) -> Void) -> IOSurface? {
        let pw = Int(box.width * density), ph = Int(box.height * density); guard pw > 0, ph > 0 else { return nil }
        if pw != w || ph != h { w = pw; h = ph; pool = [] }
        var at = pool.firstIndex { !$0.0.isInUse }
        if at == nil, pool.count < 4 {
            guard let s = IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .pixelFormat: 0x42475241, .bytesPerRow: IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, w * 4)]), let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            IOSurfaceSetValue(s, kIOSurfaceColorSpace, cs.name! as CFString)
            guard let c = CGContext(data: s.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            pool.append((s, c)); at = pool.count - 1
        }
        guard let at else { return nil }; let (s, c) = pool[at]; s.lock(options: [], seed: nil); memset(s.baseAddress, 0, s.bytesPerRow * h)
        c.saveGState(); c.translateBy(x: 0, y: Double(h)); c.scaleBy(x: density, y: -density); c.translateBy(x: -box.minX, y: -box.minY); draw(c); c.restoreGState(); c.flush(); s.unlock(options: [], seed: nil); return s
    }
    /// Shows a picture made elsewhere.
    func show(_ s: IOSurface, _ box: CGRect, _ density: Double, _ H: Double, anchor: CGPoint) { layer.contents = s; layer.contentsScale = density; layer.anchorPoint = CGPoint(x: anchor.x, y: 1 - anchor.y); layer.bounds = CGRect(origin: .zero, size: box.size); layer.position = CGPoint(x: box.minX + anchor.x * box.width, y: H - box.minY - anchor.y * box.height) }
    func free() { layer.isHidden = true; layer.contents = nil; pool = []; w = 0 }
}

/// How a cat looks: which one, its colours, its border and its clothes.
struct Look: Equatable {
    var cat = "fluffy", breed: Breed? = .black, coat = Coat.black, border = Border(), wear = Wear(), dizzy = "both"
    static let cats = [("fluffy", "House Cat"), ("persian", "Persian Cat"), ("black", "Classic Black"), ("orange", "Classic Orange")]
    /// The colours a cat has when nothing was changed.
    static func own(_ cat: String) -> (fur: UInt32, eyes: UInt32, line: UInt32) { switch cat { case "persian": (0xF4F1EC, 0x3D8FF2, 0x6E7480); case "black": (0x050505, 0xEAB73C, 0xF6F6F3); case "orange": (0xEE8E35, 0xFFF3D6, 0xF6F6F3); default: (0x111012, 0xE8A92C, 0xF6F6F3) } }
    init() {}
    init(_ s: UserDefaults) {
        cat = s.string(forKey: "cat") ?? "fluffy"; let c = cat; func hex(_ k: String) -> UInt32? { (s.object(forKey: k) as? Int).map { UInt32($0) } }; let furry = c == "fluffy" || c == "persian", fur = hex("fur.\(c)"), eyes = hex("eyes.\(c)")
        breed = furry ? Breed(persian: c == "persian", fur: fur, eyes: eyes, fluff: (s.object(forKey: "fluff.\(c)") as? Double ?? 100) / 100) : nil; coat = c == "orange" ? .orange : .black; if !furry { coat = coat.dyed(fur, eyes) }
        border = Border(style: s.object(forKey: "line.\(c)") as? Int ?? (furry ? 2 : 1), color: hex("linecolor.\(c)"), size: (s.object(forKey: "linesize.\(c)") as? Double ?? 100) / 100)
        for (id, _, _) in Wear.slots { wear[id] = s.string(forKey: "wear.\(id)") ?? "none"; if let h = hex("wearcolor.\(id)") { wear.colors[id] = h } }; dizzy = s.string(forKey: "dizzy") ?? "both"
    }
}
/// Paints any of the cats into its layers: the furry ones on the graphics chip, the flat ones as before, with clothes laid over them.
final class Painter {
    let cat = Patch(), fx = Patch(), rig = Rig(); private(set) lazy var fur = Fur(); private var hidden: Patch?
    var look = Look() { didSet { guard look != oldValue else { return }; rig.coat = look.coat; rig.dizzy = look.dizzy; if !chip { fur?.free(); hidden = nil }; if chip, let fur { if let b = look.breed { fur.breed = b }; fur.flatCat = look.breed == nil; fur.wear = look.wear; fur.border = look.border } } }
    private var chip: Bool { look.breed != nil || look.wear.any || look.border.style == 2 }
    init() { look = Look(); if let f = fur { f.breed = .black; f.border = look.border } }
    /// A still picture of a look, for the buttons in the Customize window.
    func still(_ l: Look, _ pose: Pose, pixels n: Int, half: Double, offset: (Double, Double)) -> CGImage? {
        guard let f = fur else { return nil }; let was = look; look = l; f.flatCat = l.breed == nil; f.border = l.border; f.wear = l.wear; if let b = l.breed { f.breed = b }; defer { look = was }; var out: CGImage?, below: IOSurface?; let s = Double(n) / 2 / half, p = Patch()
        if l.breed == nil { rig.border = Border(style: 0); below = p.render(CGRect(x: 0, y: 0, width: n, height: n), 1) { rig.draw($0, pose, x: Double(n) / 2 + offset.0 * s, y: Double(n) / 2 + offset.1 * s, scale: s, density: 1, extras: false) } }
        f.draw(pose, dt: 0.016, x: 0, z: 0, pixels: n, half: half, offset: offset, calm: true, wait: true, flat: below) { s in s.lock(options: .readOnly, seed: nil); out = CGContext(data: s.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage(); s.unlock(options: .readOnly, seed: nil) }
        return out
    }
    func draw(_ pose: Pose, x: Double, y: Double, s: Double, box: CGRect, density: Double, H: Double, dt: Double, hang: CGPoint, calm: Bool, view: CGRect) {
        guard chip, let fur else { fx.layer.isHidden = true; rig.border = look.border; cat.paint(box, density, H, anchor: hang) { rig.draw($0, pose, x: x, y: y, scale: s, density: density, view: view) }; return }
        var below: IOSurface?; if look.breed == nil { if hidden == nil { hidden = Patch() }; rig.border = Border(style: 0); below = hidden!.render(box, density) { rig.draw($0, pose, x: x, y: y, scale: s, density: density, view: view, extras: false) }; if below == nil { return } }
        let n = Int(min(box.width * density, 1400)); fur.draw(pose, dt: dt, x: x / s, z: y / (s * SE), pixels: n, half: box.width / 2 / s, offset: ((x - box.midX) / s, (y - box.midY) / s), calm: calm, flat: below) { [weak self] p in self?.cat.show(p, box, Double(n) / box.width, H, anchor: hang) }
        let extra = Rig.hasExtras(pose, spinner: look.breed != nil); if extra { fx.paint(box, density, H, anchor: hang) { rig.extras($0, pose, x: x, y: y, scale: s, view: view, spinner: look.breed != nil) } }; fx.layer.isHidden = !extra
    }
}

/// Runs the cat, the ball and the click spot in one screen-sized, see-through layer. Points are measured from the top left.
final class Stage {
    struct Set { var size = 1.0, look = Look(), yarn = false, sound = false, smooth = false, spot = true, top = 0.0 }
    static let base = 1.16
    let root = CALayer(), sound = Sound(); var over: ((Bool) -> Void)?
    private let paint = Painter(), yarnP = Patch(), spot = CAShapeLayer(), puffs = (0..<6).map { _ in CAShapeLayer() }
    private var catP: Patch { paint.cat }; private var fxP: Patch { paint.fx }; private var knocks: [Double] = [], shape = Shape.arrow, stillAt = 0.0
    var gpu: String { guard let f = paint.fur, f.drawn > 0 else { return "-" }; return String(format: "%.2f ms x %d", f.gpu / Double(f.drawn) * 1000, f.drawn) }
    private let yarn = Yarn(); private var cat: Brain, set = Set(), W = 100.0, H = 100.0, density = 2.0
    private(set) var state = Clip.idle, frames = 0, pointer = CGPoint(x: 50, y: 50), last: Brain.Out?, isOver = false
    private struct Held { var yarn: Bool, x = 0.0, y = 0.0, on = false, t = 0.0, demo = false, due = Double.infinity }
    private struct Demo { var t = 0.0, wait = 0.0, x, y, dir, w, h: Double }
    private var held: Held?, demo: Demo?, load = 0.0, under = false, ripples: [(x: Double, y: Double, t: Double, s: Double, l: CAShapeLayer)] = [], bumpAt: (x: Double, z: Double)?, slept = 0.0, dirty = true, yarnKey = (0.0, 0.0, 0.0)
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var scale: Double { Stage.base * set.size }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init() {
        cat = Brain(x: 50, y: 50, scale: Stage.base, calm: false); let none: [String: CAAction] = ["position": NSNull(), "hidden": NSNull(), "opacity": NSNull(), "path": NSNull(), "contents": NSNull(), "sublayers": NSNull()]; root.actions = none
        root.addSublayer(yarnP.layer); root.addSublayer(catP.layer); catP.layer.zPosition = 2; root.addSublayer(fxP.layer); fxP.layer.zPosition = 2.5
        for p in puffs { p.actions = none; p.isHidden = true; p.fillColor = rgb(0xF6F6F3); p.strokeColor = rgb(0x050505, 0.35); p.lineWidth = 0.75; p.zPosition = 4; root.addSublayer(p) }
        // the click spot: the same size whatever the cat's size, and easy to see on light and dark
        spot.actions = none; spot.path = CGPath(ellipseIn: CGRect(x: -3, y: -3, width: 6, height: 6), transform: nil); spot.fillColor = rgb(0xEAB73C); spot.strokeColor = rgb(0xFFFFFF); spot.lineWidth = 1.5; spot.zPosition = 5; spot.isHidden = true
        spot.shadowPath = CGPath(ellipseIn: CGRect(x: -4.5, y: -4.5, width: 9, height: 9), transform: nil); spot.shadowColor = rgb(0); spot.shadowOpacity = 0.55; spot.shadowRadius = 0.8; spot.shadowOffset = .zero; root.addSublayer(spot); wire()
    }
    private func wire() {
        cat.onState = { [unowned self] s, p in state = s; sound.change(s, p) }; cat.onMeow = { [unowned self] in sound.meow($0) }; cat.onHit = { [unowned self] in hit($0, $1, $2) }
    }
    func layout(_ w: Double, _ h: Double, _ d: Double) { if w == W && h == H && d == density { return }; W = w; H = h; density = d; cat.setBounds(w, h); yarn.bounds(w, set.top, h, scale, again: true); bumpAt = nil; dirty = true; spot.contentsScale = d; puffs.forEach { $0.contentsScale = d } }
    func config(_ n: Set) {
        let o = set; set = n; set.size = clamp(n.size, 0.3, 3); sound.orange = n.look.cat == "orange"; paint.look = n.look; sound.on = n.sound
        if o.size != set.size { cat.setScale(scale) }; if o.size != set.size || o.top != n.top { yarn.bounds(W, n.top, H, scale, again: false) }
        if !n.yarn { if held?.yarn == true { letGo(now) }; yarnP.free(); if isOver { isOver = false; over?(false) } }; dirty = true; slept = 0
    }

    // MARK: here or gone
    private(set) var here = false, there = 0.0; private var puff = 1.0, puffAt = CGPoint.zero, leaving = false
    var gone: Bool { !here && there == 0 && puff >= 1 }
    /// The cat shrinks away with a puff when it is not wanted, and pops up again at the pointer.
    func appear(_ v: Bool) {
        guard v != here else { return }; here = v; slept = 0
        if v {
            if there == 0 { // starts afresh, right under the pointer
                let c = Brain(x: pointer.x, y: pointer.y, scale: scale, calm: calm); c.setBounds(W, H); c.take(shape: shape); cat = c; state = .idle; last = nil; bumpAt = nil; wire(); if load > 0 { cat.setLoading(true) }; dirty = true
            }
        } else { if held != nil { letGo(now) }; endDemo(); sound.quiet() }
        spot.isHidden = !(v && set.spot); puff = calm ? 1 : 0; leaving = !v; puffAt = CGPoint(x: last?.x ?? pointer.x, y: (last?.y ?? pointer.y) - 32 * scale)
    }
    /// The kind of pointer the cat stands in for right now.
    func take(shape s: Shape) { if s != shape { shape = s; slept = 0; stillAt = now }; cat.take(shape: s) }
    private func show(_ dt: Double) {
        there = clamp(there + (here ? dt / 0.30 : -dt / 0.20)); let l = catP.layer; l.isHidden = there == 0
        if calm { l.transform = CATransform3DIdentity; l.opacity = Float(there) }
        else if there >= 1 { l.transform = CATransform3DIdentity; l.opacity = 1 }
        else {
            let t = there, k = here ? 1 + 2.4 * pow(t - 1, 3) + 1.4 * pow(t - 1, 2) : t * t * (3 - 2 * t) + 0.35 * sin(t * .pi) * t, sq = sin(t * .pi) * (here ? 0.16 : 0.22) // pops a little over its size; squeezes thin as it goes
            l.transform = CATransform3DMakeScale(max(0.001, k * (1 - sq)), max(0.001, k * (1 + sq)), 1); l.opacity = Float(min(1, t * 4))
        }
        if puff < 1 {
            puff = min(1, puff + dt / 0.34); let e = 1 - pow(1 - puff, 3), s = max(scale, 0.45)
            for (i, p) in puffs.enumerated() { let a = Double(i) / Double(puffs.count) * TAU + 0.4, d = (12 + 26 * e) * s, r = (i % 2 == 0 ? 7.0 : 5) * s * (1 - 0.75 * puff) * (leaving ? 1 : 0.75); p.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil); p.position = CGPoint(x: puffAt.x + cos(a) * d, y: H - puffAt.y + sin(a) * d * 0.8); p.opacity = Float(1 - puff * puff); p.isHidden = puff >= 1 }
        }
    }
    /// Moves the click spot; costs next to nothing, so it can follow at the screen's own pace.
    func point(_ p: CGPoint) { spot.position = CGPoint(x: p.x, y: H - p.y) }

    // MARK: paw prints and the ball
    private func hit(_ side: Side, _ x: Double, _ y: Double) {
        sound.paw(side); let s = scale, b = yarn, yaw = last?.pose.root.yaw ?? -.pi / 4
        if !calm { let l = CAShapeLayer(); l.actions = ["path": NSNull(), "opacity": NSNull(), "lineWidth": NSNull(), "onOrderOut": NSNull()]; l.fillColor = rgb(0, 0.07); l.strokeColor = rgb(0xF6F6F3); l.contentsScale = density; l.zPosition = 0.5; root.addSublayer(l); ripples.append((x, y, 0, side == .both ? s * 1.4 : s, l)) }
        guard set.yarn else { return }; let dx = b.x - x, dz = b.z - y / SE, d = hypot(dx, dz); if d > b.r + 26 * s { return }
        let a = yaw + (side == .both ? 0 : side == .left ? -0.22 : 0.22), k = d > 4 ? 0.45 / d : 0, vx = sin(a) + dx * k, vz = cos(a) + dz * k, l = max(hypot(vx, vz), 1e-9), power = (760 + 160 * s) * (side == .both ? 1.4 : 1); b.vx *= 0.2; b.vz *= 0.2; b.push(vx / l * power, vz / l * power, 210)
    }
    private func bump(_ c: Brain.Out, _ dt: Double) {
        let s = c.scale, b = yarn, yaw = c.pose.root.yaw, z = c.y / SE, cx = c.x + sin(yaw) * 6 * s, cz = z + cos(yaw) * 6 * s, vx = bumpAt.map { (c.x - $0.x) / dt } ?? 0, vz = bumpAt.map { (z - $0.z) / dt } ?? 0; bumpAt = (c.x, z); if b.y > b.r * 1.5 { return }
        let dx = b.x - cx, dz = b.z - cz, d = max(hypot(dx, dz), 1e-9), gap = 13 * s + b.r; if d >= gap { return }; let nx = dx / d, nz = dz / d, inward = (vx - b.vx) * nx + (vz - b.vz) * nz; b.x += nx * (gap - d); b.z += nz * (gap - d); if inward > 0 { b.push(nx * inward * 1.12, nz * inward * 1.12, inward > 500 ? 90 : 0) }
    }
    private func aim(_ p: CGPoint, _ r: Double) -> Bool { let o = yarn.center; return hypot(p.x - o.x, p.y - o.y) < yarn.r + r }
    private func onYarn(_ p: CGPoint) -> Bool { set.yarn && (aim(p, 14) || yarn.tail.contains { hypot(p.x - $0.x, p.y - $0.z * SE) < 12 }) }

    // MARK: pointer. Times are seconds since the Mac started.
    private func hold() { guard var h = held, !h.on else { return }; let r = yarn.r; h.due = .infinity; if h.yarn ? cat.grab(height: r * 1.45 / scale, dy: r * CE) : cat.grab(height: 2, dy: 0) { h.on = true; held = h } else { held = nil } }
    private func letGo(_ t: Double) {
        guard let h = held else { return }; held = nil
        if h.on { cat.drop(); if h.yarn { let v = hypot(yarn.vx, yarn.vz), k = v < 60 ? 0 : min(1, 1100 / v); yarn.vx *= k; yarn.vz *= k } } else if h.yarn { cat.press(.left, h.x, h.y, t * 1000) }
    }
    func move(_ p: CGPoint, _ t: Double) { pointer = p; slept = 0; stillAt = now; guard here || there > 0, demo == nil else { return }; cat.pointerMove(p.x, p.y, t * 1000); if let h = held, !h.on, hypot(p.x - h.x, p.y - h.y) > (h.yarn ? 4 : 14) { hold() } }
    func down(_ p: CGPoint, _ side: Side, _ t: Double) {
        pointer = p; slept = 0; guard here else { return }; endDemo(); knocks = knocks.filter { t - $0 < 2 } + [t]; if knocks.count >= 7 { knocks = []; held = nil; cat.trigger(.spinFall); return } // seven quick clicks knock it over
        if held != nil { letGo(t) }
        if side == .left && onYarn(p) { held = Held(yarn: true, x: p.x, y: p.y, due: now + 0.22); cat.pointerMove(p.x, p.y, t * 1000) } else { cat.press(side, p.x, p.y, t * 1000); if side == .left { held = Held(yarn: false, x: p.x, y: p.y) } }
    }
    func up(_ t: Double) { slept = 0; if held != nil { letGo(t) } }
    func scroll(_ dx: Double, _ dy: Double, _ t: Double) { slept = 0; if here { cat.scroll(dx, dy, t * 1000) } }
    func volume(_ up: Bool) { slept = 0; if here { cat.meow(up ? 1 : 0) } }

    // MARK: the moves in the menu
    func perform(_ id: String) {
        slept = 0; if id == "load" { endDemo(); load = load > 0 ? 0 : 4; cat.setLoading(load > 0); return }; if load > 0 { load = 0; cat.setLoading(false) }; endDemo()
        if id == "drag" { if !set.yarn { cat.trigger(.stretch); return }; let o = yarn.center; demo = Demo(x: o.x, y: o.y, dir: o.x > W / 2 ? -1 : 1, w: min(300, W * 0.5), h: min(110, o.y * 0.4)); cat.pointerMove(o.x, o.y, now * 1000); return }
        let c: [String: Clip] = ["move": .walk, "left": .pawLeft, "right": .pawRight, "both": .pawBoth, "gentle": .purr360, "hard": .spinFall, "scroll": .roll, "meow": .meow, "rest": .lieDown]; if let k = c[id] { cat.trigger(k) }
    }
    private func stepDemo(_ c: Brain.Out, _ dt: Double) {
        guard var d = demo else { return }; let o = yarn.center
        if held == nil { d.wait += dt; d.x = o.x; d.y = o.y; demo = d; cat.pointerMove(o.x, o.y, now * 1000); if c.away > 40 && d.wait < 2.5 { return }; if !cat.grab(height: yarn.r * 1.45 / scale, dy: yarn.r * CE) { endDemo(); return }; held = Held(yarn: true, on: true, demo: true) }
        d.t += dt; demo = d; let u = clamp((d.t - 0.35) / 2.9), a = u * u * (3 - 2 * u) * TAU; cat.pointerMove(d.x + d.dir * d.w * (1 - cos(a)) / 2, d.y - d.h * (1 - cos(a)) / 2 - d.h * 0.35 * sin(a), now * 1000); if d.t > 3.6 { endDemo() }
    }
    private func endDemo() { guard demo != nil else { return }; demo = nil; if held?.demo == true { held = nil; cat.drop(); yarn.vx = 0; yarn.vz = 0 }; cat.pointerMove(pointer.x, pointer.y, now * 1000) }

    // MARK: one frame
    func frame(_ dt: Double) {
        frames += 1; if load > 0 { load = max(0, load - dt); if load == 0 { cat.setLoading(false) } }; if let h = held, now > h.due { hold() }
        let alive = here || there > 0
        if alive {
            let n = Int((dt / 0.05).rounded(.up)), t = now * 1000; var c = Brain.Out(); for i in 1...max(1, n) { c = cat.update(dt / Double(max(1, n)), t - Double(n - i) * dt / Double(max(1, n)) * 1000) }; last = c; sound.frame(state, dt); if set.yarn { ball(c, dt) }
            let s = c.scale, box = CGRect(x: (c.x - 125 * s).rounded(), y: (c.y - 172 * s).rounded(), width: (250 * s).rounded(.up), height: (250 * s).rounded(.up))
            let view = CGRect(x: 0, y: set.top, width: W, height: H - set.top), hang = CGPoint(x: 0.5, y: 0.56)
            paint.draw(c.pose, x: c.x, y: c.y, s: s, box: box, density: density, H: H, dt: dt, hang: hang, calm: calm, view: view)
        } else { fxP.layer.isHidden = true; if set.yarn { yarn.step(dt, false) } }
        show(min(dt, 0.034))
        if set.yarn { let k = (yarn.x, yarn.z, yarn.y); if dirty || k != yarnKey { yarnKey = k; let b = yarn.box, q = 64.0, w = (b.width / q).rounded(.up) * q, h = (b.height / q).rounded(.up) * q; yarnP.paint(CGRect(x: b.minX.rounded(.down), y: b.minY.rounded(.down), width: w, height: h), density, H, anchor: .zero) { yarn.draw($0) }; yarnP.layer.isHidden = false }; let front = !under && (last.map { yarn.z * SE > $0.y } ?? false); yarnP.layer.zPosition = front ? 3 : 1 }
        for i in ripples.indices.reversed() {
            ripples[i].t += dt; let r = ripples[i]; if r.t >= 0.5 { r.l.removeFromSuperlayer(); ripples.remove(at: i); continue }
            let u = r.t / 0.5, q = r.s * (8 + 34 * (1 - pow(1 - u, 3))); r.l.path = CGPath(ellipseIn: CGRect(x: r.x - q, y: H - r.y - q * SE, width: 2 * q, height: 2 * q * SE), transform: nil); r.l.lineWidth = 2.5 * (1 - u) + 0.5; r.l.opacity = Float(1 - u)
        }
        let o = here && (held.map { $0.yarn && !$0.demo } ?? false || demo == nil && onYarn(pointer)); if o != isOver { isOver = o; over?(o) } // the window then catches the click, so the ball can be picked up
        dirty = false
    }
    private func ball(_ c: Brain.Out, _ dt: Double) {
        if demo != nil { stepDemo(c, dt) }; let mine = held.map { $0.on && $0.yarn } ?? false, b = yarn
        if mine {
            held!.t += dt; let g = c.grip?.g ?? 0, yaw = c.pose.root.yaw, hx = c.hx, hy = c.hy + b.r * CE, k = max(1 - exp(-dt / 0.035), min(1, held!.t / 0.3)), gx = c.grip.map { $0.x + sin(yaw) * b.r * 0.85 } ?? 0, gy = c.grip.map { $0.y + cos(yaw) * b.r * 0.85 * SE } ?? 0, tx = hx + (gx - hx) * g, ty = hy + (gy - hy) * g
            b.carry(b.x + (tx - b.x) * k, b.z + (ty / SE - b.z) * k, dt); bumpAt = nil
        } else if demo != nil || !aim(pointer, 34) { bump(c, dt) } else { bumpAt = nil }
        under = mine && c.grip != nil || under && c.grip != nil || under && hypot(b.x - c.x, b.z - c.y / SE) < 30 * c.scale + b.r; b.step(dt, mine)
    }
    /// Seconds until the next frame is due. Moving: 1/30 (1/60 if extra smooth). Resting: longer. Asleep for a while, or gone: never, until something happens.
    var wait: Double {
        let quick = set.smooth ? 1.0 / 60 : 1.0 / 30; if puff < 1 || there > 0 && there < 1 || here && there == 0 { return 1.0 / 60 }
        if !ripples.isEmpty || held != nil || demo != nil || set.yarn && hypot(yarn.vx, yarn.vz) > 1 { return quick }
        if !here { return .infinity }
        if shape != .arrow, now - stillAt > 1.5 { return now - stillAt > 40 ? .infinity : 0.08 } // waiting on a link: it only breathes, then holds still
        if state != .sleep { slept = 0 } else { if slept == 0 { slept = now }; return now - slept > (set.sound ? 18 : 6) ? .infinity : 0.2 }
        return state == .sit ? 0.08 : state == .loading || state == .lieDown ? 1.0 / 30 : quick
    }
    var info: String { "state=\(state) frames=\(frames) here=\(here) there=\(there) away=\(Int(last?.away ?? 0)) at=\(Int(last?.x ?? 0)),\(Int(last?.y ?? 0)) pointer=\(Int(pointer.x)),\(Int(pointer.y)) over=\(isOver) held=\(held.map { $0.on ? "on" : "wait" } ?? "-") yarn=\(Int(yarn.x)),\(Int(yarn.z * SE)) sounds=\(sound.plays)" }
}
