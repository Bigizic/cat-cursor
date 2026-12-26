import CoreGraphics
import Foundation

/// Draws the cat: a 3D skeleton skinned with ellipsoids, melted into one smooth outline and painted as a flat sticker. Ported from the Cat cursor page's rig.
typealias V = SIMD3<Double>
@inline(__always) func dot(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
@inline(__always) func cross(_ a: V, _ b: V) -> V { V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
@inline(__always) func len(_ a: V) -> Double { dot(a, a).squareRoot() }
@inline(__always) func nrm(_ a: V, _ f: V = V(0, 0, 1)) -> V { let l = len(a); return l > 1e-6 ? a / l : f }
@inline(__always) func lerp(_ a: V, _ b: V, _ t: Double) -> V { a + (b - a) * t }
@inline(__always) func bez(_ a: V, _ b: V, _ c: V, _ t: Double) -> V { let u = 1 - t; return a * (u * u) + b * (2 * u * t) + c * (t * t) }
@inline(__always) func smooth(_ v: Double, _ a: Double, _ b: Double) -> Double { let t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t) }
func rotated(_ v: V, _ k: V, _ a: Double) -> V { v * cos(a) + cross(k, v) * sin(a) + k * (dot(v, k) * (1 - cos(a))) }
struct P2 { var x, y: Double, depth = 0.0; var cg: CGPoint { CGPoint(x: x, y: y) } }
@inline(__always) func project(_ p: V) -> P2 { P2(x: p.x, y: p.z * SE - p.y * CE, depth: p.z * CE + p.y * SE) }
func rgb(_ hex: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a) }

struct Coat: Equatable {
    static func == (a: Coat, b: Coat) -> Bool { a.fur == b.fur && a.eye == b.eye && a.stripe == b.stripe && a.spin.1 == b.spin.1 }
    /// The same cat in other colours.
    func dyed(_ f: UInt32?, _ e: UInt32?) -> Coat {
        func k(_ h: UInt32, _ m: Double, _ add: Double) -> CGColor { func c(_ s: UInt32) -> Double { clamp(Double(h >> s & 255) / 255 * m + add) }; return CGColor(srgbRed: c(16), green: c(8), blue: c(0), alpha: 1) }
        return Coat(fur: f.map { rgb($0) } ?? fur, rim: f.map { ($0 >> 16 & 255) + ($0 >> 8 & 255) + ($0 & 255) > 200 ? k($0, 0.62, 0) : k($0, 1, 0.23) } ?? rim, eye: e.map { rgb($0) } ?? eye, lid: stripe == nil ? e.map { rgb($0) } ?? lid : lid, mouth: mouth, pupil: pupil, stripe: stripe == nil ? nil : f.map { k($0, 0.76, 0) } ?? stripe, spin: spin)
    }
    let fur, rim, eye, lid, mouth: CGColor, pupil: CGColor?, stripe: CGColor?, spin: (V, V)
    static let black = Coat(fur: rgb(0x050505), rim: rgb(0x414141), eye: rgb(0xEAB73C), lid: rgb(0xEAB73C), mouth: rgb(0xA32A38), pupil: nil, stripe: nil, spin: (V(255, 255, 255), V(62, 62, 62)))
    static let orange = Coat(fur: rgb(0xEE8E35), rim: rgb(0xB4520F), eye: rgb(0xFFF3D6), lid: rgb(0x4A1F06), mouth: rgb(0x6B1420), pupil: rgb(0x1D0D04), stripe: rgb(0xC55F14), spin: (V(255, 255, 255), V(190, 92, 20)))
}

struct Frame3 { // the root transform
    let r: Root, sq, kx, cy, sy, cp, sp, cr, sr: Double; var lift = 0.0
    init(_ r: Root) { self.r = r; sq = clamp(r.squash, 0.4, 2); kx = 1 / sq.squareRoot(); cy = cos(r.yaw); sy = sin(r.yaw); cp = cos(r.pitch); sp = sin(r.pitch); cr = cos(r.roll); sr = sin(r.roll) }
    func dir(_ d: V) -> V { let x1 = d.x * cr - d.y * sr, y1 = d.x * sr + d.y * cr, y2 = y1 * cp - d.z * sp, z2 = y1 * sp + d.z * cp; return V(x1 * cy + z2 * sy, y2, -x1 * sy + z2 * cy) }
    func vec(_ d: V) -> V { dir(V(d.x * kx, d.y * sq, d.z * kx)) }
    func pt(_ p: V) -> V { let q = dir(V(p.x * kx, p.y * sq - r.pivotY, p.z * kx)); return V(q.x + r.x, q.y + r.pivotY + r.y + lift, q.z + r.z) }
}
struct Limb { var hip = V(), knee = V(), paw = V(), foot = V(), dir = V(), side = 1.0, front = true }
struct Skeleton {
    var pelvis = V(), chest = V(), head = V(), mid = V(), neckCtl = V(), back = V(), HX = V(), HY = V(), HZ = V(), legs = [Limb](repeating: Limb(), count: 4), tail: [V] = [], up = 0.0, sl = 0.0, F: Frame3, tipL = V(), tipR = V()
    init(F: Frame3) { self.F = F }
    func hp(_ x: Double, _ y: Double, _ z: Double) -> V { head + HX * x + HY * y + HZ * z }
}
private let SK = V(26, 20, 21.5), HEAD = 0.8, tailN = 12
@inline(__always) private func tailR(_ i: Double) -> Double { mix(4.5, 1.7, pow(i / 12, 0.9)) }
private let NDIR = 48, MAXN = 150, FAR: Float = 30, PAD = 7.0
private let EARL = 7, EARR = 8, SKULL = 6, TAIL = 5

final class Rig {
    var coat = Coat.black, border = Border(style: 1), dizzy = "stars"
    private struct Chain { var part, a, b, rim: Int }
    private static func mem<T>(_ n: Int, _ v: T) -> UnsafeMutablePointer<T> { let p = UnsafeMutablePointer<T>.allocate(capacity: n); p.initialize(repeating: v, count: n); return p }
    private let cu = mem(MAXN, 0.0), cv = mem(MAXN, 0.0), cw = mem(MAXN, 0.0), wy = mem(MAXN, 0.0), R2 = mem(MAXN, 0.0), rad = mem(MAXN, 0.0), quu = mem(MAXN, 0.0), quv = mem(MAXN, 0.0), qvv = mem(MAXN, 0.0)
    private let ia = mem(MAXN, 0.0), ib = mem(MAXN, 0.0), ic = mem(MAXN, 0.0), gu = mem(MAXN, 0.0), gv = mem(MAXN, 0.0), sg = mem(MAXN, 0.0), part = mem(MAXN, 0)
    private let fx = mem(MAXN, 0.0), fz = mem(MAXN, 0.0), fxx = mem(MAXN, 0.0), fxz = mem(MAXN, 0.0), fzz = mem(MAXN, 0.0), fmn = mem(MAXN, 0.0)
    private let HU = mem(MAXN * NDIR, 0.0), HV = mem(MAXN * NDIR, 0.0), HH = mem(MAXN * NDIR, 0.0), HX_ = mem(MAXN * NDIR, 0.0), CS = mem(NDIR, 0.0), SN = mem(NDIR, 0.0)
    private var N = 0, chains: [Chain] = [], chestAt = 0
    private var gw = 0, gh = 0, gx = 0.0, gy = 0.0, gs = 1.0, cap = 0
    private var field: [UnsafeMutablePointer<Float>] = [], sum = mem(1, Float(0)), sharp = mem(1, Float(0)), tmp = mem(1, Float(0)), link = mem(1, Int32(0))
    init() { for i in 0..<NDIR { CS[i] = cos(Double(i) / Double(NDIR) * TAU); SN[i] = sin(Double(i) / Double(NDIR) * TAU) } }

    // MARK: skeleton
    private static func ik(_ hip: V, _ target: V, _ a1: Double, _ a2: Double, _ pole: V) -> (knee: V, paw: V) {
        var l1 = a1, l2 = a2, d = target - hip, L = len(d), paw = target; let reach = (l1 + l2) * 0.985
        if L > reach { let s = min(L / reach, 1.7); l1 *= s; l2 *= s; if L > reach * 1.7 { paw = hip + d * (reach * 1.7 / L); d = paw - hip; L = reach * 1.7 } }
        let n = nrm(d, V(0, -1, 0)), Lc = max(L, abs(l1 - l2) + 0.5); var p = pole - n * dot(pole, n); if len(p) < 0.05 { p = V(0, 1, 0) - n * n.y }
        p = nrm(p, V(0, 1, 0)); let a = clamp((l1 * l1 - l2 * l2 + Lc * Lc) / (2 * Lc), -l1, l1), h = max(0, l1 * l1 - a * a).squareRoot()
        return (hip + n * a + p * h, paw)
    }
    func solve(_ P: Pose) -> Skeleton {
        var F = Frame3(P.root); let pel = V(P.pelvis.x, P.pelvis.y, P.pelvis.z), che = V(P.chest.x, P.chest.y, P.chest.z), sv = che - pel, sd = nrm(sv), sl = len(sv), up = smooth(sd.y, 0.05, 0.85)
        let head2 = nrm(V(sv.x, 0, max(sv.z, -6) + 9 + 6 * up)), lat = V(head2.z, 0, -head2.x)
        func place(_ o: V, _ side: Double, _ l: Double, _ dn: Double, _ fw: Double, _ roll: Double) -> V { let c = cos(roll), s = sin(roll), a = side * l, b = -dn; return V(o.x, o.y + a * s + b * c, o.z) + lat * (a * c - b * s) + head2 * fw }
        var back = V(-head2.x * up, 1 - up, -head2.z * up); back = nrm(back - sd * dot(back, sd), V(0, 1, 0)); let mid = lerp(pel, che, 0.5) + back * clamp(1.5 + (28 - sl) * 0.35, -2, 7)
        F.lift = max(0, 8 - min(F.pt(pel).y - P.root.y, F.pt(che).y - P.root.y))
        let H = P.head, hf = Frame3(Root(yaw: H.yaw, pitch: H.pitch, roll: H.roll))
        var k = Skeleton(F: F); k.HX = F.vec(hf.dir(V(HEAD, 0, 0))); k.HY = F.vec(hf.dir(V(0, HEAD, 0))); k.HZ = F.vec(hf.dir(V(0, 0, HEAD)))
        k.head = F.pt(lerp(che, V(H.x, H.y, H.z), 0.85)); let hd = len(V(k.HX.y * SK.x, k.HY.y * SK.y, k.HZ.y * SK.z)); k.head.y += max(0, hd - (k.head.y - P.root.y))
        for i in 0..<4 {
            let T = P[leg: i], front = i < 2, side = i % 2 == 0 ? 1.0 : -1.0, hip = front ? place(che, side, 8.6, 5 + up, 1 + 9.5 * up, P.chest.roll) : place(pel, side, 9.2 + 2 * up, 5 - 4 * up, 2.5 * up, P.pelvis.roll)
            let lift = smooth(T.y, 4, 16), curl = clamp(T.curl), flat = nrm(V(0.1 * side, 0, 1) + head2 * 0.6), ank = V(T.x, T.y + 4.6, T.z), nd = nrm(ank - hip, V(0, -1, 0)), g = front ? -1.0 : 1.0, dl = dot(nd, lat)
            let pole = cross(nd, lat) * g + (front ? V(0, 1, 0) : head2) * (0.7 * g * dl * dl) + lat * (0.28 * side), r = Rig.ik(hip, ank, front ? 10.5 : 11.5, front ? 10.5 : 11, pole)
            let fd = nrm(nrm(r.paw - r.knee, V(0, -1, 0)) + head2 * (front ? 0.9 : 0)); var dir = nrm(lerp(flat, fd, lift * 0.85), flat); dir = nrm(lerp(dir, V(0, -1, -0.25), curl * 0.8), flat)
            var c = r.paw + dir * 1.8; c.y -= 0.2; k.legs[i] = Limb(hip: F.pt(hip), knee: F.pt(r.knee), paw: F.pt(r.paw), foot: F.pt(c), dir: dir, side: side, front: front)
        }
        // tail
        let T = P.tail, n = tailN, seg = 52.0 / 12, Y = V(0, 1, 0); var d = rotated(V(-head2.x * cos(T.lift), sin(T.lift), -head2.z * cos(T.lift)), Y, -T.side), u = rotated(V(head2.x * sin(T.lift), cos(T.lift), head2.z * sin(T.lift)), Y, -T.side)
        let p0 = pel + sd * (-9 - up) + head2 * (-3 - 7 * up) + back * (3 * (1 - up)); d = F.dir(d); u = F.dir(u); let flr = P.root.y, gnd = clamp(T.ground); var tail = [F.pt(p0)]
        if gnd != 0 { tail[0].y = max(tail[0].y, mix(tail[0].y, flr + tailR(0), gnd)) }
        let f0 = F.dir(rotated(V(-head2.x, 0, -head2.z), Y, -T.side)), l0 = hypot(f0.x, f0.z); var phx = l0 > 0.05 ? f0.x / l0 : 0, phz = l0 > 0.05 ? f0.z / l0 : 1, wPrev = 0.0
        for i in 1...n {
            let s = cross(u, d), kk = Double(i) / Double(n), w = T.wave * sin(T.phase - 3.6 * kk) * (0.15 + 0.85 * kk), bs = T.curlSide / Double(n) + (w - wPrev), bu = T.curlUp / Double(n); wPrev = w
            let d1 = nrm(d - s * tan(clamp(bs, -1.2, 1.2))), d2 = d1 * cos(bu) + u * sin(bu); u = nrm(u - d1 * (sin(bu) / max(0.2, cos(bu)))); d = nrm(d2); u = nrm(u - d * dot(u, d))
            let a = tail[i - 1]; var q = a + d * seg; let fy = flr + tailR(Double(i))
            if gnd != 0 && q.y < fy {
                let q0 = q, u0 = u, push = min(1, (fy - q.y) / seg), ny = mix(q.y, fy, gnd), dy = clamp(ny - a.y, -seg, seg), want = max(0.05, seg * seg - dy * dy).squareRoot(), k = max(0, 0.45 - (d.x * phx + d.z * phz))
                var hx = d.x + phx * k, hz = d.z + phz * k; let hl = hypot(hx, hz); hx /= hl; hz /= hl
                q = V(a.x + hx * want, ny, a.z + hz * want); d = nrm(q - a); u = u + Y * (3 * push * gnd); u = nrm(u - d * dot(u, d), Y)
                if gnd < 1 { q = lerp(q0, q, gnd); d = nrm(q - a); u = lerp(u0, u, gnd); u = nrm(u - d * dot(u, d), u0) }
            }
            let l = hypot(d.x, d.z), x = phx * (1 - l) + d.x, z = phz * (1 - l) + d.z; var m = hypot(x, z); if m == 0 { m = 1 }; phx = x / m; phz = z / m; tail.append(q)
        }
        k.pelvis = F.pt(pel); k.chest = F.pt(che); k.mid = F.pt(mid); k.neckCtl = F.pt(che + sd * 6); k.back = F.dir(back); k.up = up; k.sl = sl; k.tail = tail
        let eL = Rig.earPoint(1, P.earL, 0), eR = Rig.earPoint(-1, P.earR, 0); k.tipL = k.hp(eL.p.x, eL.p.y, eL.p.z); k.tipR = k.hp(eR.p.x, eR.p.y, eR.p.z)
        return k
    }
    private static func earPoint(_ side: Double, _ e: Ear, _ d: Double) -> (p: V, hw: Double, th: Double, a: Double, b: Double) {
        func leaf(_ a: Double, _ p: Double) -> Double { a * pow(1 - pow(1 - min(d / 34, 1), p), 0.86) }
        let o = 1 + leaf(10.4, 1.9), i = 1 + leaf(12.5, 1.6), th = 1 + leaf(9.5, 1.5), w = smooth(-d, -34, -10), a = -e.pitch * w, b = -e.splay * w
        var dx = 15.5 + (o - i) / 2 - 15, dy = 41 - d - 13, dz = -2.5 + 0.06 * d + 2, t = dy * cos(a) - dz * sin(a); dz = dy * sin(a) + dz * cos(a); dy = t; t = dx * cos(b) - dy * sin(b); dy = dx * sin(b) + dy * cos(b); dx = t
        return (V(side * (15 + dx), 13 + dy, -2 + dz), (o + i) / 2, th, a, side * b)
    }

    // MARK: volumes
    private func slice(_ pt: Int, _ c: V, _ x0: Double, _ x1: Double, _ x2: Double, _ x3: Double, _ x4: Double, _ x5: Double, _ floor: Double?) {
        let i = N; N += 1; var xx = x0, xy = x1, xz = x2, yy = x3, yz = x4, zz = x5
        if let floor { let ry = yy.squareRoot(), h = c.y - floor; if h < ry { let f = max(0.3, h / ry), s = pow(f, -0.22); xy *= f * s; yz *= f * s; yy *= f * f; xx *= s * s; xz *= s * s; zz *= s * s } }
        part[i] = pt; wy[i] = c.y; cu[i] = c.x; cv[i] = c.z * SE - c.y * CE; cw[i] = c.z * CE + c.y * SE
        let a = xx, b = xz * SE - xy * CE, d = zz * SE * SE - 2 * yz * SE * CE + yy * CE * CE, e = xz * CE + xy * SE, f = zz * SE * CE + yz * (SE * SE - CE * CE) - yy * SE * CE, w = zz * CE * CE + 2 * yz * SE * CE + yy * SE * SE
        quu[i] = a; quv[i] = b; qvv[i] = d; let det = max(a * d - b * b, 1e-6); ia[i] = d / det; ib[i] = -b / det; ic[i] = a / det; gu[i] = ia[i] * e + ib[i] * f; gv[i] = ib[i] * e + ic[i] * f; sg[i] = max(0, w - (gu[i] * e + gv[i] * f)); R2[i] = a + d; rad[i] = ((a + d) / 2).squareRoot()
        let hq = exp(-max(0, c.y) / 34), kx = 0.34 * hq, kz = 0.13 * hq, hs = 34 * (1 - hq); fx[i] = c.x + 0.34 * hs; fz[i] = c.z + 0.13 * hs
        fxx[i] = xx + 2 * kx * xy + kx * kx * yy; fxz[i] = xz + kx * yz + kz * xy + kx * kz * yy; fzz[i] = zz + 2 * kz * yz + kz * kz * yy
        let p = (fxx[i] + fzz[i]) / 2, q = hypot((fxx[i] - fzz[i]) / 2, fxz[i]); fmn[i] = max(0, pt >= EARL ? p + q : p - q).squareRoot()
    }
    private func ell(_ pt: Int, _ p: V, _ ax: V, _ ay: V, _ az: V, _ r: V) {
        let a = ax * r.x, b = ay * r.y, c = az * r.z
        slice(pt, p, a.x * a.x + b.x * b.x + c.x * c.x, a.x * a.y + b.x * b.y + c.x * c.y, a.x * a.z + b.x * b.z + c.x * c.z, a.y * a.y + b.y * b.y + c.y * c.y, a.y * a.z + b.y * b.z + c.y * c.z, a.z * a.z + b.z * b.z + c.z * c.z, nil)
    }
    private func build(_ k: Skeleton, _ pose: Pose, _ hi: Bool) {
        N = 0; chains.removeAll(keepingCapacity: true); let F = k.F, up = k.up, floor = pose.root.y, X = F.vec(V(1, 0, 0)), Y = F.vec(V(0, 1, 0)), Z = F.vec(V(0, 0, 1))
        let U = (X.x * X.x + Y.x * Y.x + Z.x * Z.x, X.x * X.y + Y.x * Y.y + Z.x * Z.y, X.x * X.z + Y.x * Y.z + Z.x * Z.z, X.y * X.y + Y.y * Y.y + Z.y * Z.y, X.y * X.z + Y.y * Y.z + Z.y * Z.z, X.z * X.z + Y.z * Y.z + Z.z * Z.z)
        func ball(_ pt: Int, _ p: V, _ r: Double, _ fl: Double?) { let q = r * r; slice(pt, p, U.0 * q, U.1 * q, U.2 * q, U.3 * q, U.4 * q, U.5 * q, fl) }
        func chain(_ pt: Int, _ from: Int, _ rim: Int) { chains.append(Chain(part: pt, a: from, b: N - 1, rim: rim)) }
        var s0 = N; let fat = clamp(pow(28 / max(k.sl, 8), 0.25), 0.93, 1.13), rp = mix(14.8, 19, up) * fat, rm = mix(14.4, 19, up) * fat, rc = mix(14.6, 16.4, up) * fat, rn = mix(10.6, 12.6, up), nb = hi ? 10 : 5, nn = hi ? 8 : 3
        for i in 0...nb { let t = Double(i) / Double(nb), r = (1 - t) * (1 - t) * rp + 2 * t * (1 - t) * rm + t * t * rc; ball(0, bez(k.pelvis, k.mid, k.chest, t), r, floor) }
        for i in 1...nn { let t = Double(i) / Double(nn); ball(0, bez(k.chest, k.neckCtl, k.head, t), mix(rc, rn, t.squareRoot()), floor) }
        chain(0, s0, 0); chestAt = s0 + nb
        for li in 0..<4 {
            let L = k.legs[li], top = lerp(L.hip, L.front ? k.chest : k.pelvis, 0.22), ctl = L.knee * 1.7 - (L.hip + L.paw) * 0.35, r0 = L.front ? 7.4 : mix(8.6, 12, up), r1 = L.front ? 6.4 : mix(7.2, 9.5, up), m = hi ? 8 : 4; s0 = N
            for i in 0...m { let t = Double(i) / Double(m); ball(1 + li, bez(top, ctl, L.paw, t), (1 - t) * (1 - t) * r0 + 2 * t * (1 - t) * r1 + t * t * 5.1, floor) }
            let d = F.vec(L.dir), a = 4.5 * 4.5, b = 49 - a, e = F.vec(nrm(cross(V(0, 1, 0), L.dir), V(1, 0, 0))), q = 5.2 * 5.2 - a
            slice(1 + li, L.foot, U.0 * a + d.x * d.x * b + e.x * e.x * q, U.1 * a + d.x * d.y * b + e.x * e.y * q, U.2 * a + d.x * d.z * b + e.x * e.z * q, U.3 * a + d.y * d.y * b + e.y * e.y * q, U.4 * a + d.y * d.z * b + e.y * e.z * q, U.5 * a + d.z * d.z * b + e.z * e.z * q, floor)
            chain(1 + li, s0, 1)
        }
        s0 = N; let T = k.tail
        for i in 0...tailN { ball(TAIL, T[i], tailR(Double(i)), nil); if hi && i < tailN { ball(TAIL, ((T[i] + T[i + 1]) * 9 - T[max(0, i - 1)] - T[min(tailN, i + 2)]) / 16, tailR(Double(i) + 0.5), nil) } }
        chain(TAIL, s0, 1); s0 = N; ell(SKULL, k.head, k.HX, k.HY, k.HZ, SK); chain(SKULL, s0, 2)
        let nE = hi ? 12 : 6
        for (pt, side, e) in [(EARL, 1.0, pose.earL), (EARR, -1.0, pose.earR)] {
            s0 = N
            for i in 0..<nE {
                let t = Double(i) / Double(nE - 1), d = 25 * (0.4 * t + 0.6 * t * t), q = Rig.earPoint(side, e, d), ca = cos(q.a), sa = sin(q.a), cb = cos(q.b), sb = sin(q.b)
                func m(_ x: Double, _ y: Double, _ z: Double) -> V { let y1 = y * ca - z * sa, z1 = y * sa + z * ca; return k.HX * (x * cb - y1 * sb) + k.HY * (x * sb + y1 * cb) + k.HZ * z1 }
                ell(pt, k.hp(q.p.x, q.p.y, q.p.z), m(1, 0, 0), m(0, 1, 0), m(0, 0, 1), V(q.hw, 1 + 0.03 * d, q.th))
            }
            chain(pt, s0, 3); s0 = N - 1; ell(SKULL, k.head, k.HX, k.HY, k.HZ, SK * 0.995); chain(pt, s0, 0)
        }
    }
    private func supports(_ step: Int) {
        for i in 0..<N { let a = quu[i], b = quv[i], d = qvv[i], x = cu[i], y = cv[i], o = i * NDIR
            for j in stride(from: 0, to: NDIR, by: step) { let c = CS[j], s = SN[j], pu = a * c + b * s, pv = b * c + d * s; HH[o + j] = x * c + y * s + (pu * c + pv * s).squareRoot() } }
    }
    private func depthAt(_ u: Double, _ v: Double, _ skip: Int) -> Double {
        var best = -1e9
        for i in 0..<N where skip >> part[i] & 1 == 0 { let x = u - cu[i], y = v - cv[i]; if x * x + y * y > R2[i] { continue }; let m = 1 - (x * x * ia[i] + 2 * x * y * ib[i] + y * y * ic[i]); if m <= 0 { continue }; best = max(best, cw[i] + gu[i] * x + gv[i] * y + (m * sg[i]).squareRoot()) }
        return best
    }

    // MARK: shadow
    private func drawShadow(_ ctx: CGContext, _ pose: Pose, _ hi: Bool, _ px: Double) {
        let al = clamp(pose.shadow.alpha) * 0.16; if al <= 0.002 { return }; let sc = pose.shadow.scale, ox = pose.root.x, oz = pose.root.z, ST = 4
        // Only its softness shows, so it is worked out on a coarse grid as a distance to the figure's outline on the floor, then stretched.
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        for i in 0..<N { let o = i * NDIR, x = ox + (fx[i] - ox) * sc, y = oz + (fz[i] - oz) * sc, a = fxx[i] * sc * sc, b = fxz[i] * sc * sc, d = fzz[i] * sc * sc, ex = a.squareRoot() + 12, ey = d.squareRoot() + 12; x0 = min(x0, x - ex); x1 = max(x1, x + ex); y0 = min(y0, y - ey); y1 = max(y1, y + ey)
            for j in stride(from: 0, to: NDIR, by: ST) { let c = CS[j], s = SN[j], pu = a * c + b * s, pv = b * c + d * s; HH[o + j] = x * c + y * s + (pu * c + pv * s).squareRoot() } }
        let g = hi ? 1.5 : 2.0, w = Int((x1 - x0) / g) + 2, h = Int((y1 - y0) / g) + 2; if w > shadeW || h > shadeH || shade == nil { shadeW = max(w + 16, shadeW); shadeH = max(h + 16, shadeH); shade = CGContext(data: nil, width: shadeW, height: shadeH, bitsPerComponent: 8, bytesPerRow: shadeW * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue); soft = [Float](repeating: 0, count: shadeW * shadeH) }
        guard let to = shade, let bytes = to.data?.assumingMemoryBound(to: UInt8.self) else { return }; let sw = shadeW, count = shadeW * shadeH
        soft.withUnsafeMutableBufferPointer { m in
            m.update(repeating: 0)
            for ch in chains {
                let jump = ch.part >= EARL && ch.b > ch.a ? ch.b - ch.a : ch.a == ch.b ? 1 : ch.part == TAIL ? 2 : 1
                for k in stride(from: ch.a, to: max(ch.b, ch.a + 1), by: jump) {
                    let k2 = min(k + jump, ch.b), o1 = k * NDIR, o2 = k2 * NDIR, f = 0.55 + (max(0, wy[k]) + max(0, wy[k2])) / 76, e = 4.5 * f, q = 1 / (2 * e); for j in stride(from: 0, to: NDIR, by: ST) { HX_[j] = max(HH[o1 + j], HH[o2 + j]) }
                    let ax = max(0, Int((-HX_[24] - e - x0) / g)), bx = min(w - 1, Int((HX_[0] + e - x0) / g) + 1), ay = max(0, Int((-HX_[36] - e - y0) / g)), by = min(h - 1, Int((HX_[12] + e - y0) / g) + 1); if ax > bx || ay > by { continue }
                    for y in ay...by { let v = y0 + (Double(y) + 0.5) * g; for x in ax...bx { let u = x0 + (Double(x) + 0.5) * g, at = y * sw + x; if m[at] >= 1 { continue }; var d = -1e9; var j = 0; while j < NDIR { let z = u * CS[j] + v * SN[j] - HX_[j]; if z > d { d = z; if d > e { break } }; j += ST }; let c = Float((e - d) * q); if c > m[at] { m[at] = min(1, c) } } }
                }
            }
            for i in 0..<count { bytes[i * 4 + 3] = UInt8(m[i] * Float(al) * 255 + 0.5) }
        }
        guard let im = to.makeImage() else { return }; ctx.saveGState(); ctx.interpolationQuality = .low
        ctx.translateBy(x: x0, y: y0 * SE); ctx.scaleBy(x: 1, y: -1); ctx.draw(im, in: CGRect(x: 0, y: -Double(shadeH) * g * SE, width: Double(shadeW) * g, height: Double(shadeH) * g * SE)); ctx.restoreGState()
    }
    private var shade: CGContext?, shadeW = 0, shadeH = 0, soft: [Float] = []

    // MARK: one flowing outline
    private func grid(_ px: Double) {
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9; for i in 0..<N { let a = quu[i].squareRoot(), b = qvv[i].squareRoot(); x0 = min(x0, cu[i] - a); x1 = max(x1, cu[i] + a); y0 = min(y0, cv[i] - b); y1 = max(y1, cv[i] + b) }
        gs = px > 3 ? 0.55 : clamp(3.2 / px, 1, 1.25); gx = ((x0 - PAD) / gs).rounded(.down) * gs; gy = ((y0 - PAD) / gs).rounded(.down) * gs; gw = Int(((x1 + PAD - gx) / gs).rounded(.up)) + 1; gh = Int(((y1 + PAD - gy) / gs).rounded(.up)) + 1
        if gw * gh > cap { cap = Int(Double(gw * gh) * 1.3); (field + [sum, sharp, tmp]).forEach { $0.deallocate() }; link.deallocate(); field = (0..<9).map { _ in Rig.mem(cap, Float(0)) }; sum = Rig.mem(cap, 0); sharp = Rig.mem(cap, 0); tmp = Rig.mem(cap, 0); link = Rig.mem(cap * 2, -1) }
    }
    private func melt(_ f: UnsafeMutablePointer<Float>, _ a: Int, _ b: Int, _ step: Int, _ k: Double, _ inset: Double = 0) {
        let o1 = a * NDIR, o2 = b * NDIR, H = HX_, c8 = NDIR / 8; for j in stride(from: 0, to: NDIR, by: step) { H[j] = max(HH[o1 + j], HH[o2 + j]) - inset }
        let x0 = max(0, Int(((-H[24] - PAD - gx) / gs).rounded(.down))), x1 = min(gw - 1, Int(((H[0] + PAD - gx) / gs).rounded(.up))), y0 = max(0, Int(((-H[36] - PAD - gy) / gs).rounded(.down))), y1 = min(gh - 1, Int(((H[12] + PAD - gy) / gs).rounded(.up))); if x0 > x1 || y0 > y1 { return }
        let h0 = H[0], h1 = H[6], h2 = H[12], h3 = H[18], h4 = H[24], h5 = H[30], h6 = H[36], h7 = H[42], mx = (cu[a] + cu[b]) / 2, my = (cv[a] + cv[b]) / 2, r2 = 0.5.squareRoot()
        let far = max((max(quu[a], qvv[a]) + abs(quv[a])).squareRoot(), (max(quu[b], qvv[b]) + abs(quv[b])).squareRoot()) + hypot(cu[a] - cu[b], cv[a] - cv[b]) / 2 - inset
        for y in y0...y1 {
            let v = gy + Double(y) * gs, vv = (v - my) * (v - my)
            for x in x0...x1 {
                let u = gx + Double(x) * gs, q = y * gw + x, old = Double(f[q]); if old < -7 { continue }
                let lim = far + min(old + k, PAD); if lim < 0 || (u - mx) * (u - mx) + vv > lim * lim { continue }
                let p = (u + v) * r2, m = (v - u) * r2; var best = u - h0, at = 0, d = p - h1; if d > best { best = d; at = c8 }; d = v - h2; if d > best { best = d; at = 2 * c8 }; d = m - h3; if d > best { best = d; at = 3 * c8 }
                d = -u - h4; if d > best { best = d; at = 4 * c8 }; d = -p - h5; if d > best { best = d; at = 5 * c8 }; d = -v - h6; if d > best { best = d; at = 6 * c8 }; d = -m - h7; if d > best { best = d; at = 7 * c8 }
                if best > old + k || best > PAD { continue }
                var j = at + step == NDIR ? 0 : at + step, r = u * CS[j] + v * SN[j] - H[j]; j = at != 0 ? at - step : NDIR - step; var l = u * CS[j] + v * SN[j] - H[j]
                if r > best { repeat { l = best; best = r; at = at + step == NDIR ? 0 : at + step; j = at + step == NDIR ? 0 : at + step; r = u * CS[j] + v * SN[j] - H[j] } while r > best }
                else { while l > best { r = best; best = l; at = at != 0 ? at - step : NDIR - step; j = at != 0 ? at - step : NDIR - step; l = u * CS[j] + v * SN[j] - H[j] } }
                let bend = 2 * best - l - r; if bend > 1e-6 { best += (r - l) * (r - l) / (8 * bend) }
                if k != 0 { let h = max(k - abs(best - old), 0) / k; f[q] = Float(min(best, old) - h * h * k / 4) } else if best < old { f[q] = Float(best) }
            }
        }
    }
    private typealias Box = (x0: Int, y0: Int, x1: Int, y1: Int)
    private var all: Box { (0, 0, gw - 1, gh - 1) }
    private func soften(_ f: UnsafeMutablePointer<Float>, _ times: Int, _ b: Box) {
        guard times > 0, b.x1 > b.x0, b.y1 > b.y0 else { return }; let w = gw, t = tmp
        for _ in 0..<times {
            for y in b.y0...b.y1 { let o = y * w + b.x0, e = y * w + b.x1; t[o] = f[o]; t[e] = f[e]; var q = o + 1; while q < e { t[q] = (f[q - 1] + 2 * f[q] + f[q + 1]) * 0.25; q += 1 } }
            var y = b.y0 + 1; while y < b.y1 { var q = y * w + b.x0; let e = y * w + b.x1; while q <= e { f[q] = (t[q - w] + 2 * t[q] + t[q + w]) * 0.25; q += 1 }; y += 1 }
        }
    }
    private static let turns: [[(Int, Int)]] = [[], [(3, 0)], [(0, 1)], [(3, 1)], [(1, 2)], [(3, 0), (1, 2)], [(0, 2)], [(3, 2)], [(2, 3)], [(2, 0)], [(0, 1), (2, 3)], [(2, 1)], [(1, 3)], [(1, 0)], [(0, 3)], []]
    private func trace(_ f: UnsafeMutablePointer<Float>, _ iso: Float, _ passes: Int, _ b: Box) -> [[CGPoint]] {
        let w = gw, n = gw * gh; var out: [[CGPoint]] = []; link.update(repeating: -1, count: n * 2); guard b.x1 > b.x0, b.y1 > b.y0 else { return out }
        for y in b.y0..<b.y1 { for q in y * w + b.x0..<y * w + b.x1 {
            let m = (f[q] < iso ? 1 : 0) | (f[q + 1] < iso ? 2 : 0) | (f[q + w + 1] < iso ? 4 : 0) | (f[q + w] < iso ? 8 : 0); if m == 0 || m == 15 { continue }
            func e(_ i: Int) -> Int { i == 0 ? q * 2 : i == 1 ? (q + 1) * 2 + 1 : i == 2 ? (q + w) * 2 : q * 2 + 1 }
            for (from, to) in Rig.turns[m] { link[e(from)] = Int32(e(to)) }
        } }
        for s in b.y0 * w * 2..<min(n, (b.y1 + 1) * w) * 2 where link[s] >= 0 {
            var p: [CGPoint] = [], e = s
            while e >= 0 && link[e] >= 0 { let q = e >> 1, dn = e & 1 == 1, a = f[q], c = f[dn ? q + w : q + 1], t = clamp(Double((iso - a) / (c - a))), x = Double(q % w), y = Double(q / w); p.append(CGPoint(x: gx + (x + (dn ? 0 : t)) * gs, y: gy + (y + (dn ? t : 0)) * gs)); let nx = Int(link[e]); link[e] = -1; e = nx }
            if p.count < 6 { continue }; let m = p.count
            for _ in 0..<passes { var r = p; for i in 0..<m { let a = p[i == 0 ? m - 1 : i - 1], c = p[i == m - 1 ? 0 : i + 1]; r[i] = CGPoint(x: (a.x + 2 * p[i].x + c.x) / 4, y: (a.y + 2 * p[i].y + c.y) / 4) }; p = r }
            out.append(p)
        }
        return out
    }
    private func curves(_ loops: [[CGPoint]]) -> CGPath {
        let c = CGMutablePath(); for p in loops { let m = p.count; func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }; c.move(to: mid(p[m - 1], p[0])); for i in 0..<m { c.addQuadCurve(to: mid(p[i], p[(i + 1) % m]), control: p[i]) }; c.closeSubpath() }
        return c
    }
    private func boxOf(_ p: Int) -> Box {
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9; for i in 0..<N where part[i] == p || p >= EARL && part[i] == SKULL { let r = rad[i] * 1.5 + 4; x0 = min(x0, cu[i] - r); x1 = max(x1, cu[i] + r); y0 = min(y0, cv[i] - r); y1 = max(y1, cv[i] + r) }
        return (max(0, Int(((x0 - gx) / gs).rounded(.down))), max(0, Int(((y0 - gy) / gs).rounded(.down))), min(gw - 1, Int(((x1 - gx) / gs).rounded(.up))), min(gh - 1, Int(((y1 - gy) / gs).rounded(.up))))
    }
    @inline(__always) private func smin(_ a: Float, _ b: Float, _ k: Float) -> Float { let h = k - abs(a - b); return (a < b ? a : b) - (h > 0 ? h * h / k / 4 : 0) }
    private func skin(_ px: Double, _ step: Int, _ k: Skeleton, _ pose: Pose) {
        grid(px); let n = gw * gh; for f in field { f.update(repeating: FAR, count: n) }
        for ch in chains { let f = field[ch.part], e = max(ch.b, ch.a + 1), leg = ch.rim == 1 && ch.part != TAIL; for i in ch.a..<e { melt(f, i, min(i + 1, ch.b), step, leg && i == e - 1 ? 2.5 : 0) } }
        let floor = pose.root.y, up = k.up, rest = (1 - smooth(k.pelvis.y - floor, 17, 24)) * (1 - smooth(abs(pose.root.roll), 0.2, 0.6)), body = field[0]
        if rest > 0.02 {
            let feet = chains.filter { $0.rim == 1 && $0.part != TAIL }.map { (i: $0.b, up: max(0, wy[$0.b] - floor - 5)) }
            for a in 0..<4 { for b in a + 1..<max(4, a + 1) { melt(body, feet[a].i, feet[b].i, step, 0, 14 * (1 - rest) + 1.2 * max(feet[a].up, feet[b].up)) }; if a < 2 && up > 0.05 { melt(body, chestAt, feet[a].i, step, 0, 14 * (1 - rest * up) + 1.2 * feet[a].up) } }
        }
        let kl = Float(0.5 + 4.5 * (1 - rest)); func times(_ s: Double) -> Int { Int((2 * s * s / (gs * gs) + 0.5).rounded(.down)) }
        for p in 1...4 { soften(field[p], times(1.1), boxOf(p)) }
        let skull = field[SKULL], eL = field[EARL], eR = field[EARR], tail = field[TAIL], l1 = field[1], l2 = field[2], l3 = field[3], l4 = field[4]
        for q in 0..<n { let b = body[q]; var c = smin(b, skull[q], 4); c = min(c, smin(b, l1[q], kl)); c = min(c, smin(b, l2[q], kl)); c = min(c, smin(b, l3[q], kl)); c = min(c, smin(b, l4[q], kl)); sum[q] = min(c, smin(skull[q], min(eL[q], eR[q]), 2)) }
        sharp.update(from: sum, count: n); soften(sum, times(1.7), all); let tl = project(k.tipL), tr = project(k.tipR); var q = 0
        for y in 0..<gh { let v = gy + Double(y) * gs, vl = (v - tl.y) * (v - tl.y), vr = (v - tr.y) * (v - tr.y); for x in 0..<gw { let u = gx + Double(x) * gs, d = min((u - tl.x) * (u - tl.x) + vl, (u - tr.x) * (u - tr.x) + vr); if d < 144 { sum[q] = sharp[q] + (sum[q] - sharp[q]) * Float(smooth(d.squareRoot(), 4, 12)) }; sum[q] = smin(sum[q], tail[q], 5); q += 1 } }
        soften(sum, 1, all)
    }

    // MARK: thin lines inside the figure
    private func drawRims(_ ctx: CGContext, _ px: Double, _ k: Skeleton) {
        let base = max(0.85, 1 / px), path = CGMutablePath()
        for ch in chains where ch.rim != 0 {
            let t = ch.rim, me = 1 << ch.part, skip = t == 1 ? me : t == 2 ? me | 1 << EARL | 1 << EARR : me | 1 << SKULL, g0 = t == 3 ? 5 : t == 2 ? 0.8 : 0.6, g1 = t == 3 ? 14 : t == 2 ? 5 : 3.6, tip = t == 3 ? project(ch.part == EARL ? k.tipL : k.tipR) : nil
            for p in trace(field[ch.part], 0, 3, boxOf(ch.part)) {
                let m = p.count; var r = [Double](repeating: 0, count: m), nx = r, ny = r, any = false
                for i in 0..<m {
                    let a = p[(i - 2 + m) % m], b = p[(i + 2) % m], dx = b.x - a.x, dy = b.y - a.y; var l = hypot(dx, dy); if l == 0 { l = 1 }; nx[i] = dy / l; ny[i] = -dx / l
                    let u = p[i].x, v = p[i].y; var w = 0.0, ws = 0.0
                    for j in ch.a...ch.b { let x = u - cu[j], y = v - cv[j], z = (x * x + y * y).squareRoot() - rad[j]; if z > 12 { continue }; let g = z > 0 ? exp(-z / 1.5) : 1; w += g * (cw[j] + gu[j] * x + gv[j] * y); ws += g }
                    if ws < 1e-9 { continue }; w /= ws; let d = depthAt(u + nx[i] * 0.6, v + ny[i] * 0.6, skip)
                    if d > -1e8 && d < w + 0.4 {
                        let yy = max(0, min(gh - 1, Int(((v - gy) / gs + 0.5).rounded(.down)))), xx = max(0, min(gw - 1, Int(((u - gx) / gs + 0.5).rounded(.down)))), deep = -Double(sum[yy * gw + xx])
                        r[i] = smooth(w - d, g0, g1) * smooth(deep, 0.8, 2.6) * (tip.map { 1 - smooth(hypot(u - $0.x, v - $0.y), 7, 15) } ?? 1); if r[i] > 0 { any = true }
                    }
                }
                if !any { continue }
                let span = max(1, Int((2.6 / gs + 0.5).rounded(.down)))
                func pass(_ pick: (Double, Double) -> Double) { var o = r; for i in 0..<m { var z = r[i]; for j in -span...span { z = pick(z, r[((i + j) % m + m) % m]) }; o[i] = z }; r = o }
                pass(max); pass(min); pass(min); pass(max); for _ in 0..<2 { var o = r; for i in 0..<m { var c = 0.0; for j in -span...span { c += r[((i + j) % m + m) % m] }; o[i] = c / Double(2 * span + 1) }; r = o }
                var s = 0; while s < m && r[s] > 0.04 { s += 1 }; if s == m { s = 0 }; var i = 0
                while i < m {
                    if r[(s + i) % m] <= 0.04 { i += 1; continue }
                    var e = i, L = 0.0, top = 0.0; while e < m && r[(s + e) % m] > 0.04 { let a = (s + e) % m, b = (a + 1) % m; L += hypot(p[b].x - p[a].x, p[b].y - p[a].y); top = max(top, r[a]); e += 1 }
                    if L > 9 && top > 0.45 { for j in i..<e { let a = p[(s + j) % m]; j == i ? path.move(to: a) : path.addLine(to: a) }; for j in stride(from: e - 1, through: i, by: -1) { let a = (s + j) % m, q = r[a] * base; path.addLine(to: CGPoint(x: p[a].x - nx[a] * q, y: p[a].y - ny[a] * q)) }; path.closeSubpath() }
                    i = e
                }
            }
        }
        ctx.setFillColor(coat.rim); ctx.addPath(path); ctx.fillPath()
    }

    // MARK: stripes
    private struct Spot { var p, n, t: V }
    private struct Look { var k: Double, s: Spot, q: P2, no: Int }
    private func band(_ path: CGMutablePath, _ half: Double, _ n: Int, _ tol: Double, _ taper: Bool = true, _ at: (Double) -> Spot) {
        var run: [Look] = [], cutA = false
        func look(_ k: Double) -> Look { let s = at(k), q = project(s.p); return Look(k: k, s: s, q: q, no: s.n.y * SE + s.n.z * CE < -0.12 ? 1 : depthAt(q.x, q.y, 0) > q.depth + tol ? 2 : 0) }
        func edge(_ seen: Look, _ hid: Look) -> (p: Look, cut: Bool, same: Bool) { var a = seen, b = hid, same = true; for _ in 0..<4 { let c = look((a.k + b.k) / 2); if c.no != 0 { b = c } else { a = c; same = false } }; return (a, b.no == 2, same) }
        func flush(_ cutB: Bool) {
            defer { run = [] }; let m = run.count; if m < 2 { return }
            var L = [0.0]; for i in 1..<m { L.append(L[i - 1] + hypot(run[i].q.x - run[i - 1].q.x, run[i].q.y - run[i - 1].q.y)) }
            let all = L[m - 1], small = smooth(all, half * 1.4, half * 4), fade = half * 4; if small <= 0.05 { return }; var A: [CGPoint] = [], B: [CGPoint] = []
            for (i, r) in run.enumerated() { var h = half * small * (taper ? pow(max(0, 1 - r.k * r.k), 0.6) : 1); if taper && cutA { h *= min(1, L[i] / fade).squareRoot() }; if taper && cutB { h *= min(1, (all - L[i]) / fade).squareRoot() }; A.append(project(r.s.p + r.s.t * h).cg); B.append(project(r.s.p - r.s.t * h).cg) }
            func side(_ L: [CGPoint]) { for i in 1..<m { path.addQuadCurve(to: CGPoint(x: (L[i - 1].x + L[i].x) / 2, y: (L[i - 1].y + L[i].y) / 2), control: L[i - 1]) }; path.addLine(to: L[m - 1]) }
            path.move(to: A[0]); side(A); B.reverse(); path.addLine(to: B[0]); side(B); path.closeSubpath()
        }
        var last: Look?
        for i in 0...n {
            let c = look(Double(i) / Double(n) * 2 - 1)
            if c.no == 0 { if let l = last, l.no != 0 { let e = edge(c, l); cutA = e.cut; if !e.same { run.append(e.p) } } else if last == nil { cutA = false }; run.append(c) }
            else if let l = last, l.no == 0 { let e = edge(l, c); if !e.same { run.append(e.p) }; flush(e.cut) }
            last = c
        }
        flush(false)
    }
    private func drawStripes(_ ctx: CGContext, _ k: Skeleton, _ pose: Pose, _ hi: Bool) {
        let F = k.F, n = hi ? 28 : 16, path = CGMutablePath(), up = k.up, T = k.tail; ctx.setFillColor(coat.stripe!)
        func ring(_ c: V, _ t: V, _ mid: V, _ r: Double, _ span: Double) -> (Double) -> Spot { let e1 = nrm(mid - t * dot(mid, t), V(0, 1, 0)), e2 = cross(t, e1); return { k in let a = k * span, d = e1 * cos(a) + e2 * sin(a); return Spot(p: c + d * r, n: d, t: t) } }
        func along(_ a: V, _ b: V, _ c: V, _ t: Double) -> V { nrm(bez(a, b, c, min(1, t + 0.05)) - bez(a, b, c, max(0, t - 0.05))) }
        let fat = clamp(pow(28 / max(k.sl, 8), 0.25), 0.93, 1.13), r0 = mix(14.8, 19, up) * fat, r1 = mix(14.4, 19, up) * fat, r2 = mix(14.6, 16.4, up) * fat
        for (t, span, w) in [(-0.02, 1.5, 1.9), (0.24, 1.95, 2.1), (0.49, 1.5, 2.1), (0.74, 1.95, 2.1), (0.98, 1.45, 1.9)] { band(path, w, n, 4, true, ring(bez(k.pelvis, k.mid, k.chest, t), along(k.pelvis, k.mid, k.chest, clamp(t)), k.back, (1 - t) * (1 - t) * r0 + 2 * t * (1 - t) * r1 + t * t * r2, span)) }
        for L in k.legs { let top = lerp(L.hip, L.front ? k.chest : k.pelvis, 0.22), out = F.dir(V(L.side, 0, 0.35)), ctl = L.knee * 1.7 - (L.hip + L.paw) * 0.35, a = L.front ? 7.4 : mix(8.6, 12, up), b = L.front ? 6.4 : mix(7.2, 9.5, up)
            for t in [0.56, 0.86] { band(path, 1.35, 10, 2.5, true, ring(bez(top, ctl, L.paw, t), along(top, ctl, L.paw, t), out, (1 - t) * (1 - t) * a + 2 * t * (1 - t) * b + t * t * 5.1, 1.35)) } }
        for i in [2.5, 4.7, 6.9, 9.1] { let j = Int(i); band(path, 1.25, 10, 2, false, ring(lerp(T[j], T[j + 1], i - Double(j)), nrm(T[j + 1] - T[j], V(0, 1, 0)), V(0, SE, CE), tailR(i), 1.75)) }
        ctx.addPath(path); ctx.fillPath(); let tip = project(T[tailN])
        if depthAt(tip.x, tip.y, 1 << TAIL) < tip.depth + 1 { let c = CGMutablePath(); for i in [10.9, 11.4, 12] { let j = min(tailN - 1, Int(i)), p = project(lerp(T[j], T[j + 1], i - Double(j))), r = tailR(i) + 0.9; c.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }; ctx.addPath(c); ctx.fillPath() }
        let ax = (nrm(k.HX), nrm(k.HY), nrm(k.HZ))
        func skull(_ l: Double, _ e: Double) -> (p: V, n: V) { let x = SK.x * sin(l), y = SK.y * cos(l) * sin(e), z = SK.z * cos(l) * cos(e); return (k.hp(x, y, z), nrm(ax.0 * (x / (SK.x * SK.x)) + ax.1 * (y / (SK.y * SK.y)) + ax.2 * (z / (SK.z * SK.z)))) }
        func line(_ p: CGMutablePath, _ l0: Double, _ e0: Double, _ l1: Double, _ e1: Double, _ w: Double, _ m: Int) { band(p, w, m, 1.2) { k in let u = (k + 1) / 2, a = skull(mix(l0, l1, u), mix(e0, e1, u)), b = skull(mix(l0, l1, u + 0.03), mix(e0, e1, u + 0.03)); return Spot(p: a.p, n: a.n, t: nrm(cross(b.p - a.p, a.n))) } }
        let h = CGMutablePath(); for s in [1.0, -1] { line(h, s * 0.98, 0.02, s * 1.5, -0.25, 1.25, 8); line(h, s * 0.94, -0.42, s * 1.42, -0.95, 1.2, 8); line(h, s * 0.36, 1.85, s * 0.42, 2.75, 1.5, 10) }; line(h, 0, 1.75, 0, 2.95, 1.7, 12); ctx.addPath(h); ctx.fillPath()
        let brow = 1 - clamp(pose.spinner.alpha); if brow > 0.01 { let b = CGMutablePath(); line(b, 0, 0.62, 0, 1.6, 1.7, 12); for s in [1.0, -1] { line(b, s * 0.27, 0.68, s * 0.3, 1.5, 1.5, 12) }; ctx.setAlpha(brow); ctx.addPath(b); ctx.fillPath(); ctx.setAlpha(1) }
    }

    // MARK: face
    private struct Mark { var u, v, f: Double, ok: Bool; var cg: CGPoint { CGPoint(x: u, y: v) } }
    private func decal(_ k: Skeleton, _ az: Double, _ el: Double, _ tol: Double = 0.3) -> (Double, Double) -> Mark {
        let d = V(sin(az) * cos(el), sin(el), cos(az) * cos(el)), p = d / len(d / SK), n = nrm(p / (SK * SK)), t = nrm(V(n.z, 0, -n.x), V(1, 0, 0)), b = cross(n, t)
        return { [unowned self] a, c in
            var q = p + t * a + b * c; q /= len(q / SK); let nn = q / (SK * SK), wy2 = k.HX.y * nn.x + k.HY.y * nn.y + k.HZ.y * nn.z, wz = k.HX.z * nn.x + k.HY.z * nn.y + k.HZ.z * nn.z, w = project(k.hp(q.x, q.y, q.z)), f = (wy2 * SE + wz * CE) / len(nn) / HEAD
            return Mark(u: w.x, v: w.y, f: f, ok: f > 0.06 && depthAt(w.x, w.y, 1 << SKULL) < w.depth + tol)
        }
    }
    private func strokeDecal(_ ctx: CGContext, _ pts: [Mark], _ closed: Bool, _ width: Double, _ minW: Double) {
        let n = pts.count, seen = pts.filter(\.ok), c = seen.count; if c < 2 { return }; ctx.setLineWidth(max(minW, width * (0.45 + 0.55 * clamp(seen.reduce(0) { $0 + $1.f } / Double(c) * 1.15)))); let p = CGMutablePath()
        if closed && c == n { p.addLines(between: pts.map(\.cg)); p.closeSubpath() } else { let s = closed ? pts.firstIndex { !$0.ok } ?? 0 : 0; var pen = false; for i in 0..<n { let q = pts[(s + i) % n]; if q.ok { pen ? p.addLine(to: q.cg) : p.move(to: q.cg); pen = true } else { pen = false } } }
        ctx.addPath(p); ctx.strokePath()
    }
    private func fill(_ ctx: CGContext, _ pts: [CGPoint], _ c: CGColor) { ctx.setFillColor(c); ctx.beginPath(); ctx.addLines(between: pts); ctx.closePath(); ctx.fillPath() }
    private func drawFace(_ ctx: CGContext, _ k: Skeleton, _ pose: Pose, _ px: Double, _ hi: Bool) {
        let e = pose.eyes, minW = 0.95 / px, open = clamp(e.open, 0, 1.25), hap = clamp(e.happy), diz = clamp(e.dizzy); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        for side in [1.0, -1] {
            let D = decal(k, side * 0.485 + clamp(e.lookX, -1, 1) * 0.09, 0.12 + clamp(e.lookY, -1, 1) * 0.09), face = smooth(D(0, 0).f, 0.08, 0.26); if face <= 0 { continue }
            ctx.setAlpha(face); var pts: [Mark] = []; let shut = max(hap, 1 - smooth(open, 0.3, 0.55)); ctx.setStrokeColor(diz > 0.5 || shut > 0.5 ? coat.lid : coat.eye)
            if diz > 0.5 { let n = hi ? 44 : 30; for i in 0...n { let t = Double(i) / Double(n), a = t * TAU * 2.15 + e.phase * side, r = 6.1 * (0.06 + 0.94 * t); pts.append(D(cos(a) * r * side, sin(a) * r)) }; strokeDecal(ctx, pts, false, 1.38, minW); continue }
            let R = 5.6 * mix(1, 0.75, diz * 2), n = hi ? 40 : 26, o = min(open, 1); var top = o > 0.12 ? mix(0.3, 1, (o - 0.12) / 0.88) : mix(-0.5, 0.3, o / 0.12), bot = mix(-0.5, -1, min(1, o / 0.3))
            let droop = 0.16 * smooth(o, 0, 0.3) * (1 - smooth(o, 0.45, 0.95)) * (1 - hap) * side; if open > 1 { top = open; bot = -open }; top = mix(top, 0.62, hap); bot = mix(bot, 0.62, hap); let shift = mix(mix(1.2, 0, o), -2, hap)
            for i in 0..<n { let a = Double(i) / Double(n) * TAU, s = sin(a); pts.append(D(cos(a) * R * mix(1, 1.04, max(hap, 1 - o)), shift + R * ((s > 0 ? top * s : -bot * s) - (s > 0 ? droop * cos(a) * s : 0)))) }
            if let pupil = coat.pupil, shut <= 0.5 { let seen = pts.filter(\.ok); if seen.count > 5 { fill(ctx, seen.map(\.cg), pupil) } }
            strokeDecal(ctx, pts, true, 1.5 * mix(1, 1.12, hap), minW)
        }
        ctx.setAlpha(1); let mo = clamp(pose.mouth.open, 0, 1.15)
        if mo > 0.03 {
            let D = decal(k, 0, -0.3, 0.6), face = smooth(D(0, 0).f, 0.06, 0.24), w = mix(2.8, 8, min(1, mo).squareRoot()), h = 12.5 * mo, top = 3.2, n = hi ? 36 : 22, ang = (0..<n).map { Double($0) / Double(n) * TAU }
            func shape(_ l: [(Double, Double)], _ c: CGColor) { let s = l.map { D($0.0, $0.1) }.filter(\.ok); if s.count >= 3 { fill(ctx, s.map(\.cg), c) } }
            if face > 0 {
                ctx.setAlpha(face); shape(ang.map { let s = sin($0); return (cos($0) * w * (s < 0 ? 1 - 0.1 * s * s : 1), top - 1.6 * mo + s * (s > 0 ? 2.2 * mo : h)) }, coat.mouth)
                shape(ang.map { let s = sin($0); return (cos($0) * w * 0.62, top - 1.6 * mo - h * 0.72 + s * h * (s > 0 ? 0.26 : 0.2)) }, rgb(0xF2878C))
                if mo > 0.35 { for s in [1.0, -1] { shape([(s * w * 0.74, top - 0.5 * mo), (s * w * 0.34, top + 0.3 * mo), (s * w * 0.52, top - 4.2 * mo)], rgb(0xFFFFFF)) } }; ctx.setAlpha(1)
            }
        }
        let al = clamp(pose.spinner.alpha) * smooth(k.HZ.y * SE + k.HZ.z * CE, -0.5, -0.15)
        if al > 0.01 {
            let D = decal(k, 0, 0.99, 5), lead = frac(pose.spinner.phase)
            for i in 0..<8 {
                let a = Double(i) / 8 * TAU, ca = sin(a), sa = cos(a); func at(_ m: Double, _ n: Double) -> Mark { D(-(ca * m) - sa * n, sa * m - ca * n) }
                let c = at(7.4, 0), vis = c.ok ? smooth(c.f, 0.16, 0.42) : 0; if vis < 0.02 { continue }; let g = smooth(frac(lead - Double(i) / 8), 0.12, 0.98), v = coat.spin.0 + (coat.spin.1 - coat.spin.0) * g
                fill(ctx, (0..<14).map { j in let h = j < 7 ? 1.0 : -1, b = Double(j % 7) / 6 * .pi - .pi / 2 + (h < 0 ? .pi : 0); return at(7.4 + h * 0.95 + cos(b) * 1.75, sin(b) * 1.75).cg }, CGColor(srgbRed: v.x / 255, green: v.y / 255, blue: v.z / 255, alpha: al * vis))
            }
        }
    }

    // MARK: effects
    private static let letters: [Character: (Double, [[(Double, Double)]])] = [
        "M": (10.6, [[(0.2, 10.3), (0.9, 0.1), (4.7, 6.6), (8.5, -0.3), (9.5, 10)]]), "E": (6.6, [[(6.3, 0.2), (0.5, 0), (0, 9.8), (6.6, 10.1)], [(-0.3, 5.1), (5.3, 4.6)]]),
        "O": (9.4, [[(5.4, -0.2), (1.5, 0.9), (-0.1, 5.2), (1.8, 9.4), (5.2, 10.1), (8.8, 8), (9.3, 4), (7.3, 0.6), (4, 0.1)]]), "W": (12, [[(0, -0.2), (2.8, 10.1), (6, 2.6), (8.9, 9.8), (12.1, -0.6)]]), "!": (1.2, [[(0.9, -0.9), (0.4, 6.3)], [(0.1, 9.7), (0.4, 10)]])]
    private static let tilt = [(-7.0, 0.7), (4, -0.8), (-3, 0.5), (6, -0.3), (9, -0.9)]
    private func pen(_ n: Double) -> Double { frac(sin(n * 127.1 + 3.7) * 43758.5453) * 2 - 1 }
    private func drawBubble(_ ctx: CGContext, _ k: Skeleton, _ f: Fx, _ view: CGRect?) {
        let loud = clamp(f.loud), e = clamp(f.meow), word = Array(loud > 0.5 ? "MEOW!" : "MEOW"), gap = 3.1, kk = f.boil * 31, s = mix(0.72, 1, loud) * mix(0.35, 1, e), ln = word.reduce(-gap) { $0 + Rig.letters[$1]!.0 + gap }, w = (ln / 2 + 10.5) * s, h = 13.6 * s
        let hd = project(k.head), fw = clamp(k.HZ.x / HEAD * 1.5, -1, 1); var x = hd.x + fw * 24, y = hd.y - 53.5 - 4 * loud; if let v = view { x = clamp(x, v.minX + w + 5, v.maxX - w - 5); y = clamp(y, v.minY + h + 4.5, v.maxY) }
        func ring(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ n: Double, _ wob: Double, _ over: Double, _ wd: Double) {
            let big = rx > 9 * s, N = big ? 64 : 24, a0 = -2.2
            func at(_ a: Double) -> CGPoint { let c = cos(a), q = sin(a), r = 1 + wob * (sin(2 * a + n) * 0.5 + sin(3 * a + n * 1.7) * 0.35 + sin(5 * a + n * 2.3) * 0.18), p = big ? 0.86 : 1; return CGPoint(x: cx + sgn(c) * pow(abs(c), p) * rx * r, y: cy + sgn(q) * pow(abs(q), p) * ry * r) }
            let oval = CGMutablePath(); oval.addLines(between: (0..<N).map { at(a0 + Double($0) / Double(N) * TAU) }); oval.closeSubpath(); ctx.setFillColor(rgb(0xFFFFFF)); ctx.addPath(oval); ctx.fillPath(); if rx < 9 * s { ctx.setStrokeColor(rgb(0xFFFFFF)); ctx.setLineWidth(wd + 3 * s); ctx.addPath(oval); ctx.strokePath() }
            let pts = (0...N).map { i -> CGPoint in let t = Double(i) / Double(N), q = at(a0 + t * (TAU + over)), o = 1 + wob * 1.5 * (smooth(t, 0.8, 1) - smooth(1 - t, 0.86, 1) * 0.5); return CGPoint(x: cx + (q.x - cx) * o, y: cy + (q.y - cy) * o) }
            func wide(_ t: Double) -> Double { wd * (0.8 + 0.3 * sin(t * 9 + n) * sin(t * 4 + 1)) * (0.45 + 0.55 * smooth(min(t, 1 - t), 0, 0.09)) }
            var L: [CGPoint] = [], R: [CGPoint] = []; for i in 0...N { let a = pts[max(0, i - 1)], b = pts[min(N, i + 1)]; var l = hypot(b.x - a.x, b.y - a.y); if l == 0 { l = 1 }; let z = wide(Double(i) / Double(N)) / 2, u = -(b.y - a.y) / l * z, v = (b.x - a.x) / l * z; L.append(CGPoint(x: pts[i].x + u, y: pts[i].y + v)); R.append(CGPoint(x: pts[i].x - u, y: pts[i].y - v)) }
            fill(ctx, L + R.reversed(), rgb(0x050505)); for (q, t) in [(pts[0], 0.0), (pts[N], 1)] { let r = wide(t) / 2; ctx.fillEllipse(in: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r)) }
        }
        ctx.setAlpha(smooth(e, 0.05, 0.4)); ctx.setLineJoin(.round); ctx.setLineCap(.round); let tx = hd.x + fw * 5, bx = x + clamp((tx - x) * 0.55, -w * 0.62, w * 0.62), under = h * (1 - pow((bx - x) / w, 2)).squareRoot() + 1.2 * s, sx = clamp(tx - bx, -8, 8) * s
        ring(bx + sx * 0.35, y + under + 4.6 * s, 3.9 * s, 3 * s, 1.3 + kk, 0.1, 0.4, 1.7 * s); ring(bx + sx, y + under + 11.2 * s, 2.2 * s, 1.8 * s, 4.1 + kk, 0.1, 0.4, 1.4 * s); ring(x, y, w, h, 0.6 + kk * 0.4, 0.045, 0.3, 3 * s)
        ctx.setStrokeColor(rgb(0x050505)); var u = x - ln / 2 * s
        for (i, ch) in word.enumerated() {
            let (wd, strokes) = Rig.letters[ch]!, di = Double(i), t = (Rig.tilt[i].0 + 1.6 * pen(di + kk)) * DEG, c = cos(t), q = sin(t)
            for (m, l) in strokes.enumerated() {
                let dm = Double(m), P = l.enumerated().map { z, a -> CGPoint in let v = di * 40 + dm * 9 + Double(z) + kk, X = (a.0 - wd / 2 + pen(v) * 0.32) * s, Y = (a.1 - 5 + pen(v + 0.5) * 0.32) * s; return CGPoint(x: u + wd / 2 * s + X * c - Y * q, y: y + Rig.tilt[i].1 * s + X * q + Y * c) }
                ctx.setLineWidth((2.45 + 0.35 * pen(di * 3 + dm)) * s); ctx.beginPath(); ctx.move(to: P[0])
                for z in 1..<P.count { let a = P[z - 1], b = P[z]
                    if ch == "O" { if z + 1 < P.count { ctx.addQuadCurve(to: CGPoint(x: (b.x + P[z + 1].x) / 2, y: (b.y + P[z + 1].y) / 2), control: b) } else { ctx.addLine(to: b) } }
                    else { let g = 0.045 * pen(di * 7 + dm * 3 + Double(z)); ctx.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 - (b.y - a.y) * g, y: (a.y + b.y) / 2 + (b.x - a.x) * g)) } }
                ctx.strokePath()
            }
            u += (wd + gap) * s
        }
        ctx.setAlpha(1)
    }
    /// A little bird on the wing, flying round a dizzy head.
    private func bird(_ c: CGContext, _ p: P2, dir: Double, flap: Double, size: Double, alpha: Double, _ i: Int) {
        let body = [rgb(0xFFD23F), rgb(0x5BC0F8), rgb(0xFF8FA3), rgb(0x8FDB7A)][i % 4], ink = rgb(0x2B2118); c.saveGState(); c.setAlpha(alpha); c.translateBy(x: p.x, y: p.y); c.scaleBy(x: dir * size * 1.25, y: size * 1.25); func e(_ x: Double, _ y: Double, _ a: Double, _ b: Double) -> CGPath { CGPath(ellipseIn: CGRect(x: x - a, y: y - b, width: 2 * a, height: 2 * b), transform: nil) }
        func poly(_ l: [(Double, Double)]) -> CGPath { let q = CGMutablePath(); q.addLines(between: l.map { CGPoint(x: $0.0, y: $0.1) }); q.closeSubpath(); return q }; let tail = poly([(-3.5, -0.3), (-7.4, -2.6), (-7.0, 1.2)]), beak = poly([(5.6, -2.8), (8.3, -1.7), (5.6, -0.9)]), wing = poly([(-2, -0.6), (1.6, -0.6), (-2.4, -1 - 6 * flap)])
        c.setStrokeColor(rgb(0xF6F6F3)); c.setLineWidth(2.4); for q in [tail, beak, e(0, 0, 4.6, 3.3), e(3.6, -2.2, 2.7, 2.6), wing] { c.addPath(q); c.strokePath() }
        c.setFillColor(body); for q in [tail, e(0, 0, 4.6, 3.3), e(3.6, -2.2, 2.7, 2.6)] { c.addPath(q); c.fillPath() }; c.setFillColor(rgb(0xF28A1E)); c.addPath(beak); c.fillPath(); c.setFillColor(rgb(0xFFFFFF, 0.55)); c.addPath(e(0.6, 1.3, 2.8, 1.6)); c.fillPath(); c.setFillColor(body); c.addPath(wing); c.fillPath(); c.setStrokeColor(rgb(0x2B2118, 0.45)); c.setLineWidth(0.5); c.addPath(wing); c.strokePath(); c.setFillColor(ink); c.addPath(e(4.3, -2.7, 0.65, 0.75)); c.fillPath(); c.restoreGState()
    }
    private func drawFx(_ ctx: CGContext, _ pose: Pose, _ k: Skeleton, front: Bool, view: CGRect?) {
        let f = pose.fx; if max(f.zzz, f.hearts, f.stars, max(f.impactL, f.impactR, f.purr, f.meow)) <= 0.01 { return }
        let ph = frac(f.phase), h = project(k.head), sticker = rgb(0xF6F6F3), amber = rgb(0xEAB73C); ctx.saveGState(); ctx.setLineJoin(.round); ctx.setLineCap(.round); defer { ctx.restoreGState() }
        if f.stars > 0.01 {
            let R = 24 * (0.7 + 0.3 * f.stars), birds = dizzy != "stars", L = (0..<(dizzy == "birds" ? 4 : dizzy == "both" ? 6 : 5)).map { i -> V in let n = dizzy == "birds" ? 4.0 : dizzy == "both" ? 6 : 5, a = (Double(i) / n + ph) * TAU; return V(cos(a) * R, 40 + 1.5 * sin(a * 2), sin(a) * R) }.enumerated().sorted { $0.element.z < $1.element.z }
            for (i, q0) in L where (q0.z < 0) != front && birds && (dizzy == "birds" || i % 2 == 0) { let r = R * 1.18 / R; bird(ctx, project(k.head + V(q0.x * r, q0.y + 2 + 2 * sin(Double(i) * 2 + ph * TAU * 2), q0.z * r)), dir: q0.z > 0 ? -1 : 1, flap: sin(ph * TAU * 9 + Double(i) * 1.7), size: mix(0.4, 1, f.stars) * (0.92 + 0.12 * q0.z / R), alpha: clamp(f.stars * 1.5), i) }
            let S = (0..<5).map { i -> V in let a = (Double(i) / 5 + ph) * TAU; return V(k.head.x + cos(a) * R, k.head.y + 40 + 1.5 * sin(a * 2), k.head.z + sin(a) * R) }.enumerated().filter { dizzy == "stars" || dizzy == "both" && $0.offset % 2 == 1 }.map(\.element).sorted { $0.z < $1.z }
            for p in S where (p.z < k.head.z) != front {
                let q = project(p), r = 4.1 * (0.85 + 0.15 * (p.z - k.head.z) / R) * mix(0.4, 1, f.stars), s = CGMutablePath(); s.addLines(between: (0..<10).map { let a = -Double.pi / 2 + Double($0) * .pi / 5, m = $0 & 1 == 1 ? r * 0.52 : r; return CGPoint(x: q.x + cos(a) * m, y: q.y + sin(a) * m) }); s.closeSubpath()
                ctx.setAlpha(clamp(f.stars * 1.5)); ctx.setStrokeColor(sticker); ctx.setLineWidth(2.6); ctx.addPath(s); ctx.strokePath(); ctx.setFillColor(amber); ctx.addPath(s); ctx.fillPath()
            }
        }
        if front && f.zzz > 0.01 { for i in 0..<3 {
            let t = frac(ph + Double(i) / 3), a = smooth(t, 0, 0.18) * (1 - smooth(t, 0.72, 1)) * f.zzz; if a < 0.02 { continue }; let s = mix(2.4, 5.4, t), w = mix(1.5, 2.2, t), z = [CGPoint(x: -s * 0.8, y: -s), CGPoint(x: s * 0.8, y: -s), CGPoint(x: -s * 0.8, y: s), CGPoint(x: s * 0.8, y: s)]
            ctx.saveGState(); ctx.setAlpha(a); ctx.translateBy(x: h.x + 17 + t * 17 + sin(t * 7) * 2.2, y: h.y - 20 - t * 30); ctx.rotate(by: -0.14 + 0.1 * sin(t * 6)); for (c, l) in [(sticker, w + 2.6), (rgb(0x3A3A3A), w)] { ctx.setStrokeColor(c); ctx.setLineWidth(l); ctx.beginPath(); ctx.addLines(between: z); ctx.strokePath() }; ctx.restoreGState()
        } }
        if front && f.hearts > 0.01 { for i in 0..<3 {
            let t = frac(ph + Double(i) / 3), a = smooth(t, 0, 0.15) * (1 - smooth(t, 0.7, 1)) * f.hearts; if a < 0.02 { continue }; let sd = i == 1 ? -1.0 : 1, s = mix(2.6, 4.8, smooth(t, 0, 0.5)), p = CGMutablePath()
            func c(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }; p.move(to: c(0, 1)); p.addCurve(to: c(-0.5, -1.05), control1: c(-1.5, -0.05), control2: c(-1.15, -1.15)); p.addCurve(to: c(0, -0.5), control1: c(-0.2, -1), control2: c(0, -0.75)); p.addCurve(to: c(0.5, -1.05), control1: c(0, -0.75), control2: c(0.2, -1)); p.addCurve(to: c(0, 1), control1: c(1.15, -1.15), control2: c(1.5, -0.05)); p.closeSubpath()
            ctx.saveGState(); ctx.setAlpha(a); ctx.translateBy(x: h.x + sd * (22 + 9 * t + 2.5 * sin(t * 9 + Double(i))), y: h.y - 14 - t * 32); ctx.rotate(by: 0.16 * sin(t * 8 + Double(i))); ctx.scaleBy(x: s, y: s); ctx.setStrokeColor(sticker); ctx.setLineWidth(2.6 / s); ctx.addPath(p); ctx.strokePath(); ctx.setFillColor(amber); ctx.addPath(p); ctx.fillPath(); ctx.restoreGState()
        } }
        if front && f.meow > 0.01 { drawBubble(ctx, k, f, view) }
        if !front && f.purr > 0.01 {
            let c = project(lerp(k.chest, k.head, 0.15)), eL = min(k.pelvis.x - 17, k.chest.x - 18, h.x - 24), eR = max(k.pelvis.x + 17, k.chest.x + 18, h.x + 24); ctx.setStrokeColor(rgb(0x8D8D8D)); ctx.setLineWidth(1.5)
            for sd in [-1.0, 1] { for i in 0..<3 { let t = frac(ph * 2 + Double(i) / 3), a = smooth(t, 0, 0.25) * (1 - smooth(t, 0.55, 1)) * f.purr; if a < 0.02 { continue }; ctx.setAlpha(a); ctx.beginPath(); ctx.addArc(center: CGPoint(x: sd > 0 ? eR - 24 : eL + 24, y: c.y), radius: 29 + t * 11, startAngle: sd > 0 ? -0.3 : .pi - 0.3, endAngle: sd > 0 ? 0.3 : .pi + 0.3, clockwise: false); ctx.strokePath() } }
        }
        let fw = k.F.dir(V(0, 0, 1)), il = f.impactL, ir = f.impactR, two = il > 0.01 && ir > 0.01
        if (fw.z > 0.1) == front { for (s, p) in two ? [(max(il, ir), lerp(k.legs[0].foot, k.legs[1].foot, 0.5))] : [(il, k.legs[0].foot), (ir, k.legs[1].foot)] where s >= 0.01 {
            let r0 = (two ? 17 : 11) + (1 - s) * 7, l = (3 + 5 * s) * (two ? 1.15 : 1), a0 = atan2(fw.x, fw.z), fy = pose.root.y * CE; ctx.setAlpha(clamp(s * 1.8))
            for (c, w) in [(sticker, 4.4), (rgb(0x2B2B2B), 2.0)] { ctx.beginPath(); for i in -2...2 { let a = a0 + Double(i) * 0.62, r1 = r0 + l * (i & 1 == 1 ? 0.6 : 1); ctx.move(to: CGPoint(x: p.x + sin(a) * r0, y: (p.z + cos(a) * r0) * SE - fy)); ctx.addLine(to: CGPoint(x: p.x + sin(a) * r1, y: (p.z + cos(a) * r1) * SE - fy)) }; ctx.setStrokeColor(c); ctx.setLineWidth(w); ctx.strokePath() }
        } }
    }

    /// Only what floats around the cat: hearts, stars, the speech bubble, the ring of dots while it waits. The furry cats borrow these.
    func extras(_ ctx: CGContext, _ pose: Pose, x: Double, y: Double, scale: Double, view: CGRect, spinner: Bool) {
        let k = solve(pose); ctx.saveGState(); ctx.translateBy(x: x, y: y); ctx.scaleBy(x: scale, y: scale); defer { ctx.restoreGState() }; for f in [false, true] { drawFx(ctx, pose, k, front: f, view: CGRect(x: (view.minX - x) / scale, y: (view.minY - y) / scale, width: view.width / scale, height: view.height / scale)) }
        let al = spinner ? clamp(pose.spinner.alpha) : 0; if al > 0.01 { let h = project(k.head), lead = frac(pose.spinner.phase); for i in 0..<8 { let a = Double(i) / 8 * TAU, g = smooth(frac(lead - Double(i) / 8), 0.12, 0.98), q = CGRect(x: h.x + sin(a) * 9 - 2, y: h.y - 40 - cos(a) * 9 - 2, width: 4, height: 4); ctx.setFillColor(rgb(0xFFFFFF, al * mix(1, 0.25, g))); ctx.setShadow(offset: .zero, blur: 3, color: rgb(0, 0.7 * al)); ctx.fillEllipse(in: q) } }
    }
    static func hasExtras(_ p: Pose, spinner: Bool) -> Bool { let f = p.fx; return max(f.zzz, f.hearts, f.stars, max(f.impactL, f.impactR, max(f.purr, f.meow, spinner ? p.spinner.alpha : 0))) > 0.01 }

    /// Paints one pose at a point of a context whose y axis points down. `density` = pixels per point.
    func draw(_ ctx: CGContext, _ pose: Pose, x: Double, y: Double, scale: Double, density: Double, view: CGRect? = nil, extras: Bool = true) {
        let px = scale * density, hi = px > 3, k = solve(pose); build(k, pose, false); ctx.saveGState(); ctx.translateBy(x: x, y: y); ctx.scaleBy(x: scale, y: scale)
        drawShadow(ctx, pose, hi, px); if extras { drawFx(ctx, pose, k, front: false, view: nil) }; if hi { build(k, pose, true) }; let step = hi ? 1 : 2; supports(step); skin(px, step, k, pose)
        if border.style == 1 { ctx.setFillColor(border.color.map { rgb($0) } ?? rgb(0xF6F6F3)); ctx.addPath(curves(trace(sum, Float(clamp(3.1 * border.size, 0.4, 6.4)), 6, all))); ctx.fillPath() }; let fur = curves(trace(sum, 0, 1, all)); ctx.setFillColor(coat.fur); ctx.addPath(fur); ctx.fillPath()
        if coat.stripe != nil { ctx.saveGState(); ctx.addPath(fur); ctx.clip(); drawStripes(ctx, k, pose, hi); ctx.restoreGState() }
        drawFace(ctx, k, pose, px, hi); drawRims(ctx, px, k); if extras { drawFx(ctx, pose, k, front: true, view: view.map { CGRect(x: ($0.minX - x) / scale, y: ($0.minY - y) / scale, width: $0.width / scale, height: $0.height / scale) }) }; ctx.restoreGState()
    }
}
