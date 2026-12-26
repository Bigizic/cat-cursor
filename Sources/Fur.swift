import AppKit
import Metal
import IOSurface

/// What makes one furry cat differ from another. Lengths of hair in cat units, colours in linear light.
struct Breed: Equatable {
    typealias C = SIMD3<Float>
    var head = 12.6, body = 4.3, ruff = 5.2, thigh = 3.4, leg = 2.6, shin = 1.7, paw = 0.9, tail0 = 3.4, tail1 = 4.6, face: Float = 0.8, flat = 0.0, pale: Float = 0
    var base = C(0.0062, 0.0056, 0.0056), spec = C(0.074, 0.077, 0.086), soft = C(0.0125, 0.0105, 0.0095), rim = C(0.060, 0.070, 0.092), edge = C(0.012, 0.0135, 0.017), fill = C(0.0085, 0.009, 0.011)
    var skin = C(0.0025, 0.0025, 0.0027), inner = C(0.034, 0.021, 0.020), iris = C(0.80, 0.40, 0.035), iris2 = C(0.36, 0.40, 0.05), nose = C(0.030, 0.023, 0.024), whisker = C(0.80, 0.80, 0.82), halo = C(0.93, 0.94, 0.97), haloA: Float = 0.75, root: Float = 0.42, pupil: Float = 0.34
    init() {}
    static let black = Breed()
    /// The cat as chosen in the Customize window: its build, its colours (nil: its own) and how long its hair is (1 = its own).
    init(persian: Bool, fur: UInt32?, eyes: UInt32?, fluff: Double) {
        self = persian ? .persian : .black
        func lin(_ h: UInt32) -> C { func c(_ s: UInt32) -> Float { let v = Double(h >> s & 255) / 255; return Float(v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) }; return C(c(16), c(8), c(0)) }
        func mid(_ a: C, _ b: C, _ t: Float) -> C { a + (b - a) * t }
        if let fur {
            let c = lin(fur), y = c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722, t = Float(smooth(Double(y), 0.0, 0.55).squareRoot()), d = Breed.black, l = Breed.persian, tone = c / max(max(c.x, max(c.y, c.z)), 0.02)
            pale = Float(smooth(Double(y), 0.03, 0.5)); base = c * 0.92 + C(repeating: 0.0045); func sheen(_ a: C, _ b: C) -> C { let v = mid(a, b, t); return mid(v, v * tone, min(1, t * 1.6)) }
            spec = sheen(d.spec, l.spec); soft = sheen(d.soft, l.soft); rim = sheen(d.rim, l.rim); edge = sheen(d.edge, l.edge); fill = sheen(d.fill, l.fill); skin = c * 0.75 + C(repeating: 0.002); inner = mid(d.inner, l.inner, t); nose = mid(d.nose, l.nose, t); whisker = l.whisker
            root = d.root + (l.root - d.root) * t; let dark = y > 0.30; halo = dark ? l.halo : d.halo; haloA = dark ? l.haloA : d.haloA * (1 - 0.5 * t)
        }
        if let eyes { let c = lin(eyes); iris = c * 0.95 + C(repeating: 0.01); iris2 = mid(c, C(repeating: 0.55), 0.22) }
        let k = fluff < 1 ? mix(0.45, 1, fluff) : mix(1, 2, fluff - 1); body *= k; ruff *= k; thigh *= k; leg *= k; shin *= k; paw *= (k + 1) / 2; tail0 *= k; tail1 *= k; face *= Float((k + 1) / 2)
    }
    /// A white Persian: round flat face, small ears set wide apart, blue eyes and a very long coat.
    static let persian = { () -> Breed in var b = Breed(); b.head = 14.8; b.body = 6.8; b.ruff = 8.6; b.thigh = 5.4; b.leg = 4.2; b.shin = 3.0; b.paw = 1.4; b.tail0 = 6.4; b.tail1 = 8.6; b.face = 1.15; b.flat = 1; b.pale = 1; b.base = C(0.70, 0.68, 0.645); b.spec = C(0.07, 0.07, 0.07); b.soft = C(0.10, 0.09, 0.08); b.rim = C(0.16, 0.18, 0.22); b.edge = C(0.14, 0.15, 0.175); b.fill = C(0.13, 0.14, 0.17); b.skin = C(0.62, 0.585, 0.57); b.inner = C(0.66, 0.36, 0.33); b.iris = C(0.06, 0.30, 0.86); b.iris2 = C(0.24, 0.62, 0.98); b.nose = C(0.66, 0.30, 0.29); b.whisker = C(0.97, 0.97, 0.97); b.halo = C(0.16, 0.18, 0.23); b.haloA = 0.30; b.root = 0.86; b.pupil = 0.40; return b }()
}

/// Draws the furry cats on the graphics chip, on the same skeleton as the flat one.
final class Fur {
    typealias F4 = SIMD4<Float>
    private struct Prim { var a = F4(), b = F4(), u = F4(), v = F4(), flow = F4(), r = F4(), wind = F4(), wear = F4() }
    private struct Eye { var c = F4(), n = F4(), u = F4(), v = F4() }
    private struct Uni { var hc = F4(), hx = F4(), hy = F4(), hz = F4(), view = F4(), misc = F4(), eye = F4(), gaze = F4(), nose = F4(), base = F4(), spec = F4(), soft = F4(), rim = F4(), edge = F4(), fill = F4(), skin = F4(), inner = F4(), iris = F4(), iris2 = F4(), noseCol = F4(), whisker = F4(), halo = F4(), look = F4(), line = F4(), suit = F4(), suit2 = F4(), trim = F4(), eyes = (Eye(), Eye()), ears = (Eye(), Eye()) }
    private struct Seed { var d = F4(), r = F4(), c = F4(), id = SIMD4<UInt32>() }
    private struct Sway { var at = V(), vel = V(), q = V(), w = V(), new = true }
    private enum K { static let body: Float = 0, neck: Float = 1, leg: Float = 2, paw: Float = 3, tail: Float = 4, muzzle: Float = 5, head: Float = 6, nose: Float = 8, mouth: Float = 9 }
    var breed = Breed.black { didSet { if breed != oldValue { seedsFor = -1 } } }
    /// What it wears and the line around it. `flat`: only clothes, for one of the flat cats, whose picture is given with every drawing.
    var wear = Wear(), border = Border(), flatCat = false
    private var A = Anchors(), skull = 0, under: [IOSurfaceID: MTLTexture] = [:]
    private let dev: MTLDevice, queue: MTLCommandQueue, growP: MTLComputePipelineState, hairP, skinP, earP, eyeP, gearP, joinP: MTLRenderPipelineState, depth: MTLDepthStencilState
    private let solver = Rig(); private var P: [Prim] = [], sways: [Sway] = [], seeds: MTLBuffer?, hairs: MTLBuffer?, count = 0, seedsFor = -1, clock = 0.0
    private var msaa: MTLTexture?, zed: MTLTexture?, flat: MTLTexture?, pool: [(IOSurface, MTLTexture)] = [], w = 0, h = 0, order = 0, shown = 0
    private(set) var gpu = 0.0, drawn = 0
    /// Nil on a Mac whose graphics chip can't do it; the flat cat then stands in.
    init?() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }; dev = d; queue = q
        do {
            let l = try d.makeLibrary(source: furShader, options: nil); growP = try d.makeComputePipelineState(function: l.makeFunction(name: "grow")!)
            func pipe(_ v: String, _ f: String, _ n: Int = 4, blend: Bool = false) throws -> MTLRenderPipelineState {
                let p = MTLRenderPipelineDescriptor(); p.vertexFunction = l.makeFunction(name: v); p.fragmentFunction = l.makeFunction(name: f); p.rasterSampleCount = n; p.colorAttachments[0].pixelFormat = .bgra8Unorm; if n > 1 { p.depthAttachmentPixelFormat = .depth32Float }
                if blend { let c = p.colorAttachments[0]!; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha }
                return try d.makeRenderPipelineState(descriptor: p) }
            hairP = try pipe("hairV", "flat", blend: true); skinP = try pipe("skinV", "skinF"); earP = try pipe("earV", "earF"); eyeP = try pipe("eyeV", "eyeF"); gearP = try pipe("gearV", "gearF", blend: true); joinP = try pipe("fullV", "joinF", 1)
        } catch { NSLog("Cat Cursor: %@", "\(error)"); return nil }
        let s = MTLDepthStencilDescriptor(); s.depthCompareFunction = .less; s.isDepthWriteEnabled = true; guard let z = d.makeDepthStencilState(descriptor: s) else { return nil }; depth = z
    }
    private func f4(_ v: V, _ w: Double = 0) -> F4 { F4(Float(v.x), Float(v.y), Float(v.z), Float(w)) }
    private func f4(_ v: Breed.C, _ w: Float = 0) -> F4 { F4(v.x, v.y, v.z, w) }

    // MARK: the body of the moment
    private func cone(_ a: V, _ b: V, _ ra: Double, _ rb: Double, _ kind: Float, _ flow: V, _ fur: Double, _ g: Int, side: V, inset: Double = 0.7, wear: (Double, Double, Double) = (0, 0, 0)) {
        let ax = nrm(b - a, V(0, 1, 0)), u = nrm(side - ax * dot(side, ax), nrm(cross(ax, V(0, 0, 1)), V(1, 0, 0))); P.append(Prim(a: f4(a, ra), b: f4(b, rb), u: f4(u, Double(kind)), v: f4(cross(ax, u), Double(g)), flow: f4(flow, fur), r: F4(), wind: F4(0, 0, 0, Float(inset)), wear: F4(Float(wear.0), Float(wear.1), Float(wear.2), 0)))
    }
    private static let low = (-0.10, 0.46, 1.0), high = (0.46, 0.90, 1.0), collar = (0.90, 1.5, 1.0), sleeve = (0.80, -0.12, 2.0)
    private func build(_ p: Pose, _ U: inout Uni) {
        let k = solver.solve(p), F = k.F, B = breed, fl = B.flat, HS = B.head, hx = nrm(k.HX), hy = nrm(k.HY), hz = nrm(k.HZ), HC = lerp(k.head, k.chest, 0.17) + hz * 2, down = V(0, -1, 0), up = k.up, spine = nrm(k.pelvis - k.chest), fwd = F.dir(V(0, 0, 1)), X = F.dir(V(1, 0, 0)), Y = V(0, 1, 0), mouth = clamp(p.mouth.open, 0, 1.15)
        func H(_ x: Double, _ y: Double, _ z: Double) -> V { HC + (hx * x + hy * y + hz * z) * HS }
        P.removeAll(keepingCapacity: true); let bf = nrm(spine + down * 0.45), rump = mix(11.5, 14.5, up), bar = mix(11, 12.5, up)
        cone(k.pelvis, k.mid - Y, rump, bar, K.body, bf, B.body, 0, side: X, wear: Fur.low); cone(k.mid - Y, k.chest, bar, 11, K.body, bf, B.body, 0, side: X, wear: Fur.high); cone(k.chest, lerp(k.chest, HC, 0.8), 10.2, 7.6, K.neck, nrm(down + (k.chest - HC) * 0.03 + fwd * 0.25), B.ruff, 0, side: X, wear: Fur.collar)
        for (i, L) in k.legs.enumerated() {
            let d1 = nrm(L.knee - L.hip), d2 = nrm(L.paw - L.knee), g = 1 + i
            if L.front { cone(lerp(L.hip, k.chest, 0.2), L.knee, 6.2, 4.3, K.leg, nrm(d1 + down), B.leg, g, side: X, wear: Fur.sleeve); cone(L.knee, L.paw, 4.2, 3.1, K.leg, nrm(d2 + down * 0.4), B.shin, g, side: X) }
            else { cone(lerp(L.hip, k.pelvis, 0.15), L.knee, mix(8.2, 9.8, up), mix(5.4, 7, up), K.leg, nrm(d1 + spine * 0.6 + down * 0.6), B.thigh, g, side: X); cone(L.knee, L.paw, mix(4.6, 5.4, up), 3.2, K.leg, nrm(d2 + down * 0.4), B.shin * 1.2, g, side: X) }
            let q = F.dir(L.dir), f = nrm(V(q.x, q.y * 0.6, q.z)), s = nrm(cross(Y, f), V(1, 0, 0)), c = L.foot - Y * 0.9; cone(L.paw - Y * 1.2, c + f * 1.6, 3.3, 3.0, K.paw, nrm(f + down * 0.2), B.paw, g, side: s, inset: 0.5)
            for t in [-1.0, -0.36, 0.36, 1] { let q = c + f * (4.0 - 0.75 * t * t) + s * (t * 2.75) - Y * 0.55; cone(q - f * 1.4, q, 1.55, 1.6, K.paw, f, B.paw * 0.7, g, side: s, inset: 0.35) }
        }
        var s = X; for i in 0..<k.tail.count - 1 { let d = nrm(k.tail[i + 1] - k.tail[i]); s = nrm(s - d * dot(s, d), nrm(cross(d, Y), X)); func r(_ j: Int) -> Double { mix(3.0, 1.6, Double(j) / 12) }; cone(k.tail[i], k.tail[i + 1], r(i), r(i + 1), K.tail, d, mix(B.tail0, B.tail1, sin(min(1, Double(i) / 7) * .pi / 2)) * (i > 9 ? mix(0.9, 0.7, Double(i - 9) / 2) : 1), 5, side: s) }
        func ell(_ c: V, _ r: V, _ kind: Float, _ fur: Double, _ g: Int = 6, inset: Double = 0.55) { P.append(Prim(a: f4(c, 1), b: f4(c, 1), u: f4(hx, Double(kind)), v: f4(hy, Double(g)), flow: f4(-hz, fur), r: f4(r * HS, 1), wind: F4(0, 0, 0, Float(inset)))) }
        // the head: a Persian's is rounder, and its nose sits high between the eyes
        let mz = mix(0.88, 0.70, fl), my = mix(-0.37, -0.33, fl), ny = mix(-0.235, -0.13, fl), nzz = mix(1.075, 0.93, fl), fc = Double(B.face)
        skull = P.count; ell(H(0, 0.08, -0.05), V(mix(0.93, 1.02, fl), mix(0.80, 0.88, fl), mix(0.92, 0.88, fl)), K.head, 2.4 * fc)
        for s in [1.0, -1] { ell(H(s * mix(0.47, 0.50, fl), mix(-0.24, -0.27, fl), 0.26), V(0.45, 0.42, 0.46) * mix(1, 1.16, fl), K.head, 3.0 * fc); ell(H(s * mix(0.175, 0.20, fl), my, mz), V(mix(0.235, 0.27, fl), mix(0.19, 0.20, fl), 0.22), K.muzzle, 0.8 * fc); cone(H(s * 0.3, 0.42, 0.55), H(s * 0.52, 0.36, 0.42), 0.2 * HS, 0.2 * HS, K.head, -hz, 1.6 * fc, 6, side: hy, inset: 0.55) }
        cone(H(0, 0.3, 0.66), H(0, mix(-0.2, -0.1, fl), mix(0.96, 0.80, fl)), 0.24 * HS, 0.135 * HS, K.muzzle, -hz, 0.7 * fc, 6, side: hx, inset: 0.4); ell(H(0, my - 0.19 - 0.26 * mouth, mz - 0.14), V(0.2, 0.15, 0.2), K.muzzle, 1.0 * fc)
        ell(H(0, my - 0.10 - 0.17 * mouth, mz + 0.07), V(0.10 + 0.07 * mouth, 0.01 + 0.19 * mouth, 0.17), mouth > 0.04 ? K.mouth : K.muzzle, 0, 7, inset: mouth > 0.04 ? 0 : 1); ell(H(0, ny, nzz - 0.05), V(0.135, 0.092, 0.085), K.nose, 0, 7, inset: 0)
        let e = p.eyes, gz = hz * 0.9 + hx * (e.lookX * 0.4) + hy * (e.lookY * 0.4) + V(0, SE, CE) * 0.25, er = mix(0.285, 0.30, fl) * HS
        func eye(_ s: Double) -> Eye { let n = nrm(hz + hx * (s * mix(0.36, 0.28, fl)) + hy * 0.06), t = nrm(hy - n * dot(hy, n)), r = nrm(cross(t, n)), a = s * mix(0.2, 0.06, fl); return Eye(c: f4(H(s * mix(0.415, 0.46, fl), mix(0.06, 0.02, fl), mix(0.645, 0.62, fl)), er), n: f4(n, fl), u: f4(r * cos(a) + t * sin(a)), v: f4(t * cos(a) - r * sin(a))) }
        func ear(_ s: Double, _ e: Ear) -> Eye { let tilt = mix(0.33, 0.62, fl) + e.splay * 0.7, pit = e.pitch - 0.05, v = nrm(hx * (s * sin(tilt)) + hy * cos(tilt) + hz * sin(-pit)), w0 = nrm(hz + hx * (s * 0.42)), w = nrm(w0 - v * dot(w0, v)), u = nrm(cross(v, w)); return Eye(c: f4(H(s * mix(0.55, 0.64, fl), mix(0.58, 0.56, fl), 0.02), mix(1.02, 0.66, fl) * HS), n: f4(u, mix(0.47, 0.36, fl) * HS), u: f4(v), v: f4(w, s)) }
        A = Anchors(HC: HC, hx: hx, hy: hy, hz: hz, hs: HS, neck: lerp(k.chest, HC, 0.50), neckAxis: nrm(HC - k.chest), neckR: 8.7 + B.ruff * 0.42, chest: k.chest, pelvis: k.pelvis, back: nrm(k.back), side: X, fwd: nrm(fwd), bodyR: 11.5 + B.body * 0.4, floor: p.root.y, time: clock, nose: V(0, ny, nzz), eye: V(mix(0.415, 0.46, fl), mix(0.06, 0.02, fl), mix(0.93, 0.92, fl)))
        U.eyes = (eye(1), eye(-1)); U.ears = (ear(1, p.earL), ear(-1, p.earR)); U.hc = f4(HC, HS); U.hx = f4(hx); U.hy = f4(hy); U.hz = f4(hz); U.eye = F4(Float(clamp(e.open)), Float(clamp(e.happy)), Float(clamp(e.dizzy)), Float(e.phase)); U.gaze = f4(gz, Double(B.pupil)); U.nose = F4(0, Float(ny), Float(nzz), 1)
        U.eyes.0.v.w = Float(clamp(p.shadow.alpha)); U.eyes.1.v.w = B.haloA
        U.base = f4(B.base, B.pale); U.spec = f4(B.spec); U.soft = f4(B.soft); U.rim = f4(B.rim); U.edge = f4(B.edge); U.fill = f4(B.fill); U.skin = f4(B.skin, B.pale); U.inner = f4(B.inner); U.iris = f4(B.iris); U.iris2 = f4(B.iris2); U.noseCol = f4(B.nose, B.pale > 0.5 ? 0.15 : 0.2); U.whisker = f4(B.whisker, 0.9); U.halo = f4(B.halo); U.look = F4(B.face, 1, B.root, Float(mouth))
    }

    /// The body of a flat cat, seen only by what it hides.
    private func buildFlat(_ p: Pose, _ U: inout Uni) {
        let k = solver.solve(p), F = k.F, up = k.up, X = F.dir(V(1, 0, 0)), HS = 20.0, hx = nrm(k.HX), hy = nrm(k.HY), hz = nrm(k.HZ), d = V(0, -1, 0), fat = clamp(pow(28 / max(k.sl, 8), 0.25), 0.93, 1.13), rp = mix(14.8, 19, up) * fat, rm = mix(14.4, 19, up) * fat, rc = mix(14.6, 16.4, up) * fat, rn = mix(10.6, 12.6, up); P.removeAll(keepingCapacity: true)
        cone(k.pelvis, k.mid, rp, (rp + 2 * rm + rc) / 4, K.body, d, 1, 0, side: X, inset: 0, wear: Fur.low); cone(k.mid, k.chest, (rp + 2 * rm + rc) / 4, rc, K.body, d, 1, 0, side: X, inset: 0, wear: Fur.high); cone(k.chest, lerp(k.neckCtl, k.head, 0.5), rc, rn, K.neck, d, 1, 0, side: X, inset: 0, wear: Fur.collar)
        for (i, L) in k.legs.enumerated() { let c = L.knee * 1.7 - (L.hip + L.paw) * 0.35, top = lerp(L.hip, L.front ? k.chest : k.pelvis, 0.22), m = bez(top, c, L.paw, 0.5), r0 = L.front ? 7.4 : mix(8.6, 12, up), r1 = L.front ? 6.4 : mix(7.2, 9.5, up); cone(top, m, r0, r1, K.leg, d, 1, 1 + i, side: X, inset: 0, wear: L.front ? Fur.sleeve : (0, 0, 0)); cone(m, L.foot, r1, 5, K.leg, d, 1, 1 + i, side: X, inset: 0) }
        for i in 0..<k.tail.count - 1 { cone(k.tail[i], k.tail[i + 1], 3.5, 3, K.tail, d, 1, 5, side: X, inset: 0) }
        skull = P.count; P.append(Prim(a: f4(k.head, 1), b: f4(k.head, 1), u: f4(hx, Double(K.head)), v: f4(hy, 6), flow: f4(d, 1), r: f4(V(26, 20, 21.5) * 0.8, 1), wind: F4()))
        A = Anchors(HC: k.head, hx: hx, hy: hy, hz: hz, hs: HS, neck: lerp(k.chest, k.head, 0.46), neckAxis: nrm(k.head - k.chest), neckR: mix(14.2, 15, up), chest: k.chest, pelvis: k.pelvis, back: nrm(k.back), side: X, fwd: nrm(F.dir(V(0, 0, 1))), bodyR: rc, floor: p.root.y, time: clock, nose: V(0, -0.22, 0.84), eye: V(0.41, 0.10, 0.80), flat: true)
        U.hc = f4(k.head, HS); U.hx = f4(hx); U.hy = f4(hy); U.hz = f4(hz); U.halo = F4(0.92, 0.92, 0.90, 0)
    }

    // MARK: hair with weight
    /// Every part of the body drags its hair behind it: it streams back in a run, swings on when the cat stops, and settles.
    private func sway(_ dt: Double, _ x: Double, _ z: Double, calm: Bool) {
        if sways.count != P.count { sways = .init(repeating: Sway(), count: P.count) }; let n = max(1, Int((dt / 0.008).rounded(.up))), h = dt / Double(n)
        for i in P.indices {
            let m = (P[i].a + P[i].b) * 0.5; var s = sways[i]; let at = V(Double(m.x) + x, Double(m.y), Double(m.z) + z), mv = (at - s.at) / max(dt, 1e-3)
            if s.new || calm || len(at - s.at) > 160 { s = Sway(at: at, new: false) } else {
                let v0 = s.vel; for j in 1...n { let v = lerp(v0, mv, Double(j) / Double(n)), a = (mv - v0) / max(dt, 1e-3), l = len(v), drag = v * (-0.0042 / (1 + l * 0.0035)); s.w += ((drag - s.q) * 170 - s.w * 9.5 - a * 0.055) * h; s.q += s.w * h; let q = len(s.q); if q > 0.85 { s.q *= 0.85 / q; s.w *= 0.6 } }
                s.vel = mv; s.at = at }
            sways[i] = s; let i0 = P[i].wind.w; P[i].wind = f4(s.q); P[i].wind.w = i0
        }
    }

    // MARK: where every hair grows; fixed once, so the coat never flickers
    private struct RNG { var s: UInt64; mutating func u() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s >> 11) / 9007199254740992 }; mutating func n() -> Double { (u() + u() + u()) * 2 - 3 }; mutating func v() -> V { V(n(), n(), n()) } }
    private func hash(_ a: Int, _ b: Int, _ c: Int) -> UInt64 { var h = UInt64(bitPattern: Int64(a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)) &* 0x9E3779B97F4A7C15; h ^= h >> 31; h = h &* 0xBF58476D1CE4E5B9; h ^= h >> 29; return h | 1 }
    private func span(_ q: Prim) -> Double { let d = q.b - q.a; return Double(d.x * d.x + d.y * d.y + d.z * d.z).squareRoot() }
    private func sow(_ total: Int) {
        var S: [Seed] = [], r = RNG(s: 88172645463325252), w: [Double] = []; S.reserveCapacity(total + 4000)
        for q in P { if q.v.w > 6.5 { w.append(0); continue }; let k = q.u.w, f = k == K.head ? 3.4 : k == K.muzzle || k == K.paw ? 3.2 : k == K.tail ? 1.7 : 1, l = q.r.w > 0.5 ? 0 : span(q), m = q.r.w > 0.5 ? Double(q.r.x + q.r.y + q.r.z) / 3 : Double(q.a.w + q.b.w) / 2; w.append((12.57 * m * m + 6.283 * m * l) * f) }
        let all = w.reduce(0, +)
        for (i, q) in P.enumerated() { let e = q.r.w > 0.5, l = span(q), m = Double(q.a.w + q.b.w) / 2, cell = 0.7 + Double(q.flow.w) * 0.24
            for _ in 0..<Int(w[i] / all * Double(total)) {
                var s = Seed(); var d = nrm(r.v()), t = 0.0, key = (0, 0, 0)
                if e { key = (Int((d.x * Double(q.r.x) / cell).rounded(.down)), Int((d.y * Double(q.r.y) / cell).rounded(.down)), Int((d.z * Double(q.r.z) / cell).rounded(.down)) &* 64 + i) }
                else { t = r.u() * (l + 2 * m) - m; t = l > 0.01 ? t / l : 0; let a = r.u() * TAU; d = V(cos(a), sin(a), (t < 0 ? -1 : 1) * r.u() * 3.5); key = (Int((a * m / cell).rounded(.down)), Int((t * l / cell * 0.7).rounded(.down)), i) }
                var c = RNG(s: hash(key.0, key.1, key.2)); _ = c.u(); let cl = c.v(); s.d = f4(d, t); s.r = F4(Float(r.u()), Float(r.u()), Float(r.u()), Float(r.u())); s.c = f4(cl, 0.92 + 0.16 * c.u()); s.id = .init(UInt32(i), 0, UInt32(c.u() * 65535), 0); S.append(s)
            } }
        for e in 0..<2 { for j in 0..<total / 14 { let tuft = j % 24 == 0, side = e == 0 ? 1.0 : -1; var s = Seed(), v = r.u() * 1.08 - 0.08, q = r.u() * 2 - 1; let f = tuft || r.u() < 0.5 ? 1.0 : -1; if tuft { v = r.u() * 0.6; q = -side * (0.35 + 0.6 * r.u()) } else if f > 0 && abs(q) < 0.8 && v < 0.93 { continue }
            s.d = F4(Float(q), Float(v), Float(f), tuft ? 1 : 0); s.r = F4(Float(r.u()), Float(r.u()), 0, 0); s.c = f4(r.v(), 1); s.id = .init(UInt32(e), 1, 0, 0); S.append(s) } }
        let fl = breed.flat, ny = mix(-0.29, -0.25, fl), z = mix(1.05, 0.88, fl)
        for sd in [1.0, -1] {
            for i in 0..<9 { let a = Double(i / 3), c = Double(i % 3); S.append(Seed(d: F4(Float(sd * (0.24 + 0.055 * c)), Float(ny - 0.065 * a), Float(z - 0.05 * c), 0.10), r: F4(1.3, 0, 0, 0), c: f4(V(sd, 0.20 - 0.21 * a + r.n() * 0.05, 0.30 - 0.12 * c), 1.15 + 0.3 * r.u()), id: .init(0, 2, 0, 0))) }
            for i in 0..<3 { let c = Double(i); S.append(Seed(d: F4(Float(sd * (0.36 + 0.05 * c)), 0.42, 0.72, 0.075), r: F4(0, 0, 0, 0), c: f4(V(sd * (0.25 + 0.3 * c), 1, 0.45), 0.62), id: .init(0, 2, 0, 0))) } }
        count = S.count; seeds = dev.makeBuffer(bytes: S, length: S.count * MemoryLayout<Seed>.stride); hairs = dev.makeBuffer(length: S.count * 96, options: .storageModePrivate)
    }

    // MARK: one picture
    /// Paints the pose and hands over the finished surface on the main thread. `box`: half its width in cat units, and where the cat's floor point lies from its centre.
    func draw(_ pose: Pose, dt: Double, x: Double, z: Double, pixels n: Int, half: Double, offset: (Double, Double), calm: Bool, wait: Bool = false, flat below: IOSurface? = nil, _ done: @escaping (IOSurface) -> Void) {
        if n != w { w = n; h = n; pool = []; func tex(_ f: MTLPixelFormat, _ s: Int, _ u: MTLTextureUsage) -> MTLTexture? { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: n, height: n, mipmapped: false); d.usage = u; d.storageMode = s > 1 && dev.supportsFamily(.apple1) ? .memoryless : .private; if s > 1 { d.textureType = .type2DMultisample; d.sampleCount = s }; return dev.makeTexture(descriptor: d) }; msaa = tex(.bgra8Unorm, 4, .renderTarget); zed = tex(.depth32Float, 4, .renderTarget); flat = tex(.bgra8Unorm, 1, [.renderTarget, .shaderRead]) }
        var at = pool.firstIndex { !$0.0.isInUse }
        if at == nil, pool.count < 4 {
            guard let s = IOSurface(properties: [.width: n, .height: n, .bytesPerElement: 4, .bytesPerRow: IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, n * 4), .pixelFormat: 0x42475241]) else { return }; IOSurfaceSetValue(s, kIOSurfaceColorSpace, CGColorSpace.sRGB)
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: n, height: n, mipmapped: false); d.usage = .renderTarget; d.storageMode = dev.hasUnifiedMemory ? .shared : .managed; guard let t = dev.makeTexture(descriptor: d, iosurface: s, plane: 0) else { return }; pool.append((s, t)); at = pool.count - 1
        }
        guard let at, let msaa, let zed, let flat, let cb = queue.makeCommandBuffer() else { return }; let (surface, target) = pool[at], px = Double(n) / (2 * half)
        var U = Uni(); if flatCat { buildFlat(pose, &U) } else { build(pose, &U) }; clock += dt; sway(dt, x, z, calm: calm)
        let s = P[skull].wind, bw = P[1].wind; A.wind = V(Double(s.x), Double(s.y), Double(s.z)); A.bodyWind = V(Double(bw.x), Double(bw.y), Double(bw.z)); let G = wear.any ? Tailor(A, wear).P : []
        if let c = Tailor.suit(wear) { U.suit = c.0; U.suit2 = c.1; U.trim = c.2 }
        if let h = border.color { let c = Tailor.lin(h); U.halo = F4(Float(c.x), Float(c.y), Float(c.z), 0) }; let e = U.halo; func up(_ v: Float) -> Float { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }; U.halo = border.color == nil && !flatCat ? e : F4(up(e.x), up(e.y), up(e.z), 0)
        U.line = F4(Float(border.style), Float((border.style == 1 ? (flatCat ? 3.1 : 2.2) : 2.6) * border.size), border.style == 1 ? 1 : border.color != nil || flatCat ? 0.95 : breed.haloA, flatCat ? 1 : 0); let want = Int(clamp(12000 * px, 18000, 72000) / 4000) * 4000; if !flatCat, want != seedsFor { seedsFor = want; sow(want) }
        U.view = F4(Float(offset.0), Float(offset.1), Float(1 / half), Float(px)); U.misc = F4(Float(pose.root.y), Float(clock), Float(P.count), calm ? 0 : 0.075); guard flatCat || seeds != nil && hairs != nil, let body = dev.makeBuffer(bytes: P, length: P.count * MemoryLayout<Prim>.stride) else { return }
        surface.incrementUseCount(); let ul = MemoryLayout<Uni>.stride
        let gear = G.isEmpty ? nil : dev.makeBuffer(bytes: G, length: G.count * MemoryLayout<Piece>.stride)
        if !flatCat, let c = cb.makeComputeCommandEncoder() { c.setComputePipelineState(growP); c.setBuffer(hairs, offset: 0, index: 0); c.setBuffer(seeds, offset: 0, index: 1); c.setBuffer(body, offset: 0, index: 2); c.setBytes(&U, length: ul, index: 3); c.dispatchThreads(MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: growP.threadExecutionWidth, height: 1, depth: 1)); c.endEncoding() }
        let r = MTLRenderPassDescriptor(), a = r.colorAttachments[0]!; a.texture = msaa; a.resolveTexture = flat; a.loadAction = .clear; a.storeAction = .multisampleResolve; a.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); r.depthAttachment.texture = zed; r.depthAttachment.loadAction = .clear; r.depthAttachment.clearDepth = 1; r.depthAttachment.storeAction = .dontCare
        if let c = cb.makeRenderCommandEncoder(descriptor: r) {
            c.setDepthStencilState(depth); c.setVertexBytes(&U, length: ul, index: 1); c.setFragmentBytes(&U, length: ul, index: 1); c.setVertexBuffer(body, offset: 0, index: 0)
            c.setRenderPipelineState(skinP); c.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 14 * 10 * 6, instanceCount: P.count)
            if !flatCat { c.setRenderPipelineState(earP); c.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 8 * 8 * 6, instanceCount: 4)
            c.setRenderPipelineState(eyeP); c.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 2); c.setRenderPipelineState(hairP); c.setVertexBuffer(hairs, offset: 0, index: 0); c.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 12, instanceCount: count) }
            if let gear { c.setRenderPipelineState(gearP); c.setVertexBuffer(gear, offset: 0, index: 0); c.setFragmentBuffer(gear, offset: 0, index: 0); c.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 22 * 14 * 6, instanceCount: G.count) }; c.endEncoding()
        }
        let j = MTLRenderPassDescriptor(); j.colorAttachments[0].texture = target; j.colorAttachments[0].loadAction = .dontCare; j.colorAttachments[0].storeAction = .store
        if let c = cb.makeRenderCommandEncoder(descriptor: j) { c.setRenderPipelineState(joinP); c.setFragmentTexture(flat, index: 0); c.setFragmentTexture(below.flatMap(texture) ?? flat, index: 1); c.setFragmentBuffer(body, offset: 0, index: 0); c.setFragmentBytes(&U, length: ul, index: 1); c.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); c.endEncoding() }
        if !dev.hasUnifiedMemory, let b = cb.makeBlitCommandEncoder() { b.synchronize(resource: target); b.endEncoding() }
        order += 1; let mine = order
        cb.addCompletedHandler { [weak self] c in let t = c.gpuEndTime - c.gpuStartTime; if wait { return }; DispatchQueue.main.async { surface.decrementUseCount(); guard let self else { return }; self.gpu += t; self.drawn += 1; if mine > self.shown { self.shown = mine; done(surface) } } }
        cb.commit(); if wait { cb.waitUntilCompleted(); surface.decrementUseCount(); gpu += cb.gpuEndTime - cb.gpuStartTime; drawn += 1; if let e = cb.error { print(e) }; done(surface) }
    }
    private func texture(_ s: IOSurface) -> MTLTexture? {
        let id = IOSurfaceGetID(s); if let t = under[id] { return t }; if under.count > 8 { under = [:] }; let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: s.width, height: s.height, mipmapped: false); d.usage = .shaderRead; d.storageMode = dev.hasUnifiedMemory ? .shared : .managed; let t = dev.makeTexture(descriptor: d, iosurface: s, plane: 0); under[id] = t; return t
    }
    func free() { under = [:]; pool = []; w = 0; msaa = nil; zed = nil; flat = nil; sways = []; shown = order }
}
