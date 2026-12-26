import Foundation
import CoreGraphics

/// Everything a cat can wear, and how it is put on. All of it is built from four simple shapes, so it bends and swings with the cat.
struct Wear: Equatable {
    var hat = "none", face = "none", neck = "none", body = "none", back = "none", colors: [String: UInt32] = [:]
    var any: Bool { hat != "none" || face != "none" || neck != "none" || body != "none" || back != "none" }
    subscript(s: String) -> String { get { switch s { case "hat": hat; case "face": face; case "neck": neck; case "body": body; default: back } } set { switch s { case "hat": hat = newValue; case "face": face = newValue; case "neck": neck = newValue; case "body": body = newValue; default: back = newValue } } }
    static let slots: [(id: String, title: String, items: [(id: String, name: String)])] = [
        ("hat", "Hat", [("none", "None"), ("santa", "Santa Hat"), ("halo", "Angel Halo"), ("horns", "Devil Horns"), ("jester", "Joker Hat"), ("crown", "Crown"), ("party", "Party Hat"), ("wizard", "Wizard Hat"), ("top", "Top Hat"), ("antlers", "Antlers"), ("beanie", "Woolly Hat"), ("flowers", "Flower Crown"), ("bow", "Hair Bow"), ("phones", "Headphones"), ("feelers", "Bee Feelers")]),
        ("face", "Face", [("none", "None"), ("shades", "Sunglasses"), ("glasses", "Round Glasses"), ("red", "Red Nose"), ("mask", "Hero Mask")]),
        ("neck", "Neck", [("none", "None"), ("scarf", "Scarf"), ("bell", "Bell Collar"), ("bowtie", "Bow Tie"), ("ruff", "Joker Ruff"), ("bandana", "Bandana"), ("pearls", "Pearls")]),
        ("body", "Clothes", [("none", "None"), ("sweater", "Christmas"), ("plain", "Plain Jumper"), ("stripes", "Striped Top"), ("jester", "Joker Suit"), ("tux", "Tuxedo"), ("hero", "Hero Suit"), ("bee", "Bee Suit"), ("dots", "Pajamas"), ("hearts", "Rainbow")]),
        ("back", "Back", [("none", "None"), ("cape", "Cape"), ("angel", "Angel Wings"), ("devil", "Devil Wings"), ("butterfly", "Butterfly")])]
    /// Whole outfits, one click each.
    static let looks: [(name: String, wear: Wear)] = [
        ("Nothing", Wear()), ("Christmas", Wear(hat: "santa", neck: "scarf", body: "sweater")), ("Reindeer", Wear(hat: "antlers", face: "red", neck: "bell")), ("Angel", Wear(hat: "halo", back: "angel")), ("Devil", Wear(hat: "horns", neck: "bowtie", back: "devil")), ("Joker", Wear(hat: "jester", neck: "ruff", body: "jester")),
        ("King", Wear(hat: "crown", back: "cape")), ("Wizard", Wear(hat: "wizard", face: "glasses", back: "cape", colors: ["back": 0x3B2A8C])), ("Superhero", Wear(face: "mask", body: "hero", back: "cape")), ("Gentleman", Wear(hat: "top", neck: "bowtie", body: "tux")), ("Party", Wear(hat: "party", face: "shades", body: "hearts")), ("Bee", Wear(hat: "feelers", body: "bee", back: "butterfly")), ("Winter", Wear(hat: "beanie", neck: "scarf", body: "plain")), ("DJ", Wear(hat: "phones", face: "shades", body: "stripes")), ("Spring", Wear(hat: "flowers", back: "butterfly"))]
}
/// The line around a cat: style 0 none, 1 line, 2 glow. `size` 1 = the usual width. Colour nil: the cat's own.
struct Border: Equatable { var style = 2, color: UInt32?, size = 1.0 }

/// One piece: a bent tube, a ball, a ring or a cloth. Same layout as in the shader.
struct Piece { var a = SIMD4<Float>(), b = SIMD4<Float>(), c = SIMD4<Float>(), d = SIMD4<Float>(), color = SIMD4<Float>(), color2 = SIMD4<Float>() }
enum Stuff { static let cloth = 0.0, metal = 1.0, glow = 2.0, fluff = 3.0, checks = 4.0, stripes = 5.0, dots = 6.0, rainbow = 7.0, glass = 8.0 }

/// Where things are fastened on the body of the moment.
struct Anchors { var HC = V(), hx = V(), hy = V(), hz = V(), hs = 1.0, neck = V(), neckAxis = V(), neckR = 0.0, chest = V(), pelvis = V(), back = V(), side = V(), fwd = V(), bodyR = 0.0, floor = 0.0, wind = V(), bodyWind = V(), time = 0.0, muzzle = 1.0, nose = V(), eye = V(), flat = false
    func H(_ x: Double, _ y: Double, _ z: Double) -> V { HC + (hx * x + hy * y + hz * z) * hs } }

struct Tailor {
    let A: Anchors, w: Wear; private(set) var P: [Piece] = []
    private func f(_ v: V, _ k: Double = 0) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), Float(k)) }
    static func lin(_ h: UInt32) -> SIMD3<Double> { func c(_ s: UInt32) -> Double { let v = Double(h >> s & 255) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return .init(c(16), c(8), c(0)) }
    private func col(_ h: UInt32, _ m: Double) -> SIMD4<Float> { f(Tailor.lin(h), m) }
    mutating func tube(_ a: V, _ m: V, _ b: V, _ ra: Double, _ rb: Double, _ c: UInt32, _ s: Double = Stuff.cloth, _ c2: UInt32 = 0xFFFFFF) { P.append(Piece(a: f(a, ra), b: f(b, rb), c: f(m), d: f(A.hx, 0), color: col(c, s), color2: col(c2, 0))) }
    mutating func ball(_ p: V, _ u: V, _ v: V, _ w: V, _ c: UInt32, _ s: Double = Stuff.cloth, _ c2: UInt32 = 0xFFFFFF) { P.append(Piece(a: f(p), b: f(u), c: f(v), d: f(w, 1), color: col(c, s), color2: col(c2, 0))) }
    mutating func ring(_ p: V, _ u: V, _ v: V, _ r: Double, _ c: UInt32, _ s: Double = Stuff.cloth, from: Double = 0, to: Double = TAU, _ c2: UInt32 = 0xFFFFFF, alpha: Double = 1) { P.append(Piece(a: f(p, r), b: f(u, from), c: f(v, to), d: f(V(), 2), color: col(c, s), color2: f(Tailor.lin(c2), alpha))) }
    mutating func skin(_ a: V, _ b: V, _ e: V, _ c: UInt32) { P.append(Piece(a: f(a), b: f(b), c: f(e), d: f(nrm(cross(b - a, e - a)), 4), color: col(c, Stuff.cloth), color2: col(c, 0))) }
    mutating func cloth(_ a: V, _ b: V, _ back: V, _ side: V, spread: Double, _ c: UInt32, _ c2: UInt32) { P.append(Piece(a: f(a, spread), b: f(b, A.floor), c: f(back), d: f(side, 3), color: col(c, Stuff.cloth), color2: col(c2, 0))) }

    init(_ a: Anchors, _ wear: Wear) { A = a; w = wear; if A.flat && w.back != "none" { for s in [1.0, -1] { tube(A.H(s * 0.45, 0.6, -0.4), A.H(s * 0.62, 1.1, -0.4), A.H(s * 0.72, 1.72, -0.4), A.hs * 0.42, A.hs * 0.06, 0, 9) } }; hat(); face(); neck(); back() }
    private func tint(_ s: String, _ d: UInt32) -> UInt32 { w.colors[s] ?? d }

    private mutating func hat() {
        let h = A.hs, x = A.hx, y = A.hy, z = A.hz, W = A.wind, top = 0.80; func r(_ k: Double) -> Double { k * h }
        switch w.hat {
        case "santa":
            let c = tint("hat", 0xC8202B), tip = A.H(0.72, 1.28, -0.25) + W * r(0.55); tube(A.H(0, top - 0.02, -0.08), A.H(0.02, 1.95, -0.12) + W * r(0.2), tip, r(0.56), r(0.09), c); ring(A.H(0, top, -0.08), (x - y * 0.05) * r(0.56), z * r(0.54), r(0.145), 0xF7F5F0, Stuff.fluff); ball(tip, x * r(0.19), y * r(0.19), z * r(0.19), 0xF7F5F0, Stuff.fluff)
        case "halo":
            let c = tint("hat", 0xFFD968), p = A.H(0, (A.flat ? 2.02 : 1.62) + 0.035 * sin(A.time * 2.2), -0.05) + W * r(0.12); ring(p, x * r(0.70), (z * 0.95 + y * -0.30) * r(0.70), r(0.05), c, Stuff.glow); for i in 1...4 { ring(p, x * r(0.70), (z * 0.95 + y * -0.30) * r(0.70), r(0.05 + 0.035 * Double(i)), c, Stuff.glow, alpha: 0.26 / Double(i)) }
        case "horns":
            let c = tint("hat", 0xD3202A); for s in [1.0, -1] { tube(A.H(s * 0.27, 0.78, 0.18), A.H(s * 0.42, 1.18, 0.2), A.H(s * 0.24, 1.50, 0.26), r(0.15), r(0.015), c, Stuff.metal) }
        case "jester":
            let c = tint("hat", 0x6C2BA8), d: UInt32 = 0x3FA34D, g: UInt32 = 0xF2C230; for (s, a) in [(1.0, c), (-1.0, d)] { let t = A.H(s * 1.18, 1.10, 0.05) + W * r(0.45); tube(A.H(s * 0.16, 0.80, -0.05), A.H(s * 0.62, 1.95, 0), t, r(0.42), r(0.05), a); ball(t - y * r(0.06), x * r(0.12), y * r(0.12), z * r(0.12), g, Stuff.metal) }
            let t = A.H(0, 1.38, 0.62) + W * r(0.4); tube(A.H(0, 0.82, 0.02), A.H(0, 1.75, 0.2), t, r(0.36), r(0.05), g); ball(t, x * r(0.11), y * r(0.11), z * r(0.11), c, Stuff.metal); ring(A.H(0, 0.80, -0.03), x * r(0.56), z * r(0.54), r(0.10), g, Stuff.stripes, 0x6C2BA8)
        case "crown":
            let c = tint("hat", 0xF0B429); for i in 0..<9 { let a = Double(i) / 9 * TAU, q = V(sin(a) * 0.47, 0, cos(a) * 0.45), p = A.H(q.x, 0.84, q.z - 0.05), t = A.H(q.x * 1.18, i % 1 == 0 ? 1.24 : 1.1, q.z * 1.18 - 0.05); tube(p, (p + t) * 0.5, t, r(0.17), r(0.02), c, Stuff.metal); ball(t, x * r(0.055), y * r(0.055), z * r(0.055), i % 2 == 0 ? 0xE0264B : 0x2E7BE6, Stuff.metal) }
            for dy in [0.80, 0.90] { ring(A.H(0, dy, -0.05), x * r(0.49), z * r(0.47), r(0.075), c, Stuff.metal) }
        case "party":
            let c = tint("hat", 0xF2559A), t = A.H(0.10, 1.72, -0.08); tube(A.H(0, 0.80, -0.05), A.H(0.05, 1.26, -0.06), t, r(0.42), r(0.02), c, Stuff.stripes, 0xFFE066); for i in 0..<9 { let a = Double(i) * 2.4, d = (x * cos(a) + z * sin(a) + y * (0.4 + 0.12 * Double(i % 4))); tube(t, t + d * r(0.10), t + d * r(0.21) + W * r(0.1), r(0.035), r(0.02), [0x47C8FF, 0xFFE066, 0xFFFFFF][i % 3]) }
        case "wizard":
            let c = tint("hat", 0x3B2A8C), t = A.H(-0.45, 2.02, -0.42) + W * r(0.4); ring(A.H(0, 0.80, -0.05), x * r(0.62), z * r(0.60), r(0.06), c); ball(A.H(0, 0.79, -0.05), x * r(0.98), y * r(0.055), z * r(0.95), c, Stuff.dots, 0xFFD95A); tube(A.H(0, 0.80, -0.05), A.H(0.06, 1.72, -0.08), t, r(0.56), r(0.02), c, Stuff.dots, 0xFFD95A); ring(A.H(0, 0.88, -0.05), x * r(0.55), z * r(0.53), r(0.055), 0xF0B429, Stuff.metal)
        case "top":
            let c = tint("hat", 0x1B1B20); ball(A.H(0, 0.80, -0.05), x * r(0.84), y * r(0.05), z * r(0.80), c); tube(A.H(0, 0.82, -0.05), A.H(0.01, 1.14, -0.06), A.H(0.03, 1.46, -0.08), r(0.47), r(0.52), c); ball(A.H(0.03, 1.47, -0.08), x * r(0.52), y * r(0.04), z * r(0.50), c); ring(A.H(0, 0.92, -0.05), x * r(0.46), z * r(0.44), r(0.075), 0xB3202C)
        case "antlers":
            let c = tint("hat", 0x7A4A24); for s in [1.0, -1] { let a = A.H(s * 0.22, 0.80, 0.05), m = A.H(s * 0.34, 1.25, 0), b = A.H(s * 0.72, 1.72, 0.02); tube(a, m, b, r(0.085), r(0.045), c); tube(A.H(s * 0.35, 1.18, 0.01), A.H(s * 0.24, 1.38, 0.1), A.H(s * 0.22, 1.55, 0.16), r(0.06), r(0.035), c); tube(A.H(s * 0.50, 1.44, 0), A.H(s * 0.68, 1.44, 0.03), A.H(s * 0.90, 1.52, 0.08), r(0.055), r(0.03), c) }; ring(A.H(0, 0.62, 0.05), x * r(0.80), (y * 0.98 + z * 0.1) * r(0.22), r(0.05), 0xB3202C, from: 0, to: .pi)
        case "beanie":
            let c = tint("hat", 0x2F7FBF); ball(A.H(0, 0.66, -0.08), x * r(0.70), y * r(0.60), z * r(0.70), c, Stuff.stripes, 0xF2F2EE); ring(A.H(0, 0.76, -0.06), x * r(0.62), z * r(0.62), r(0.13), 0xF2F2EE, Stuff.fluff); ball(A.H(0, 1.36, -0.08) + W * r(0.08), x * r(0.20), y * r(0.20), z * r(0.20), 0xF2F2EE, Stuff.fluff)
        case "flowers":
            ring(A.H(0, 0.76, -0.02), x * r(0.60), z * r(0.60), r(0.045), 0x4E8F3A); let c: [UInt32] = [tint("hat", 0xF27BA5), 0xFFFFFF, 0xF9C846, 0xB48CF0]; for i in 0..<9 { let a = Double(i) / 9 * TAU, q = A.H(sin(a) * 0.62, 0.80, cos(a) * 0.62 - 0.02), o = nrm(x * sin(a) + z * cos(a) + y * 0.7), u = nrm(cross(y, o), x), v = cross(o, u); for j in 0..<5 { let b = Double(j) / 5 * TAU, e = u * cos(b) + v * sin(b); ball(q + e * r(0.095), e * r(0.085), cross(o, e) * r(0.07), o * r(0.035), c[i % 4]) }; ball(q + o * r(0.03), u * r(0.05), v * r(0.05), o * r(0.04), i % 4 == 2 ? 0x8A4B1C : 0xF9C846) }
        case "bow":
            let c = tint("hat", 0xF0559A), p = A.H(0.40, 0.86, 0.28); for s in [1.0, -1] { let d = nrm(x * s + y * (0.30 * s)); ball(p + d * r(0.24), d * r(0.25), y * r(0.18), z * r(0.10), c) }; ball(p + z * r(0.05), x * r(0.09), y * r(0.09), z * r(0.09), c)
        case "phones":
            let c = tint("hat", 0xECEEF2), a = 0.30; ring(A.H(0, 0.10, -0.12), x * r(1.02), y * r(0.95), r(0.07), c, Stuff.metal, from: a, to: .pi - a); for s in [1.0, -1] { ball(A.H(s * 0.98, 0.22, -0.10), x * r(0.14), y * r(0.30), z * r(0.28), c, Stuff.metal); ball(A.H(s * 1.09, 0.22, -0.10), x * r(0.07), y * r(0.19), z * r(0.18), 0x35D0E0, Stuff.glow) }
        case "feelers":
            let c = tint("hat", 0x2A2118); for s in [1.0, -1] { let t = A.H(s * 0.55, 1.62, 0.42) + W * r(0.4); tube(A.H(s * 0.16, 0.80, 0.22), A.H(s * 0.20, 1.45, 0.25), t, r(0.045), r(0.035), c); ball(t, x * r(0.12), y * r(0.12), z * r(0.12), 0xF2B81E, Stuff.metal) }
        default: break
        }
    }
    private mutating func face() {
        let h = A.hs, x = A.hx, y = A.hy, z = A.hz, e = A.eye, f = e.z + (A.flat ? 0.10 : 0.10); func r(_ k: Double) -> Double { k * h }
        switch w.face {
        case "shades", "glasses":
            let dark = w.face == "shades", c = tint("face", dark ? 0x101014 : 0x8A5A2B); for s in [1.0, -1] { let n = nrm(z + x * (s * 0.38)), u = nrm(cross(y, n)), p = A.H(s * e.x * 1.03, e.y, f) ; if dark { ball(p, u * r(0.37), y * r(0.29), n * r(0.07), c, Stuff.glass) } else { ring(p, u * r(0.36), y * r(0.36), r(0.035), c, Stuff.metal) }; tube(p + u * (s * r(0.34)) + y * r(0.08), A.H(s * 0.92, e.y + 0.14, 0.42), A.H(s * 0.98, e.y + 0.16, 0.05), r(0.035), r(0.03), c, Stuff.metal) }; tube(A.H(-0.12, e.y + 0.05, f + 0.16), A.H(0, e.y + 0.10, f + 0.19), A.H(0.12, e.y + 0.05, f + 0.16), r(0.035), r(0.035), c, Stuff.metal)
        case "red": let n = A.nose; ball(A.H(0, n.y, n.z + 0.05), x * r(0.18), y * r(0.17), z * r(0.17), tint("face", 0xE0202A), Stuff.metal)
        case "mask": let c = tint("face", 0x1F4FB8); for s in [1.0, -1] { let n = nrm(z + x * (s * 0.38)), u = nrm(cross(y, n)); ring(A.H(s * e.x, e.y, f - 0.03), u * r(0.37), y * r(0.32), r(0.085), c); tube(A.H(s * (e.x + 0.35), e.y + 0.05, f - 0.18), A.H(s * 0.95, e.y + 0.08, 0.3), A.H(s * 0.98, e.y + 0.08, -0.1), r(0.09), r(0.05), c) }; tube(A.H(-0.14, e.y + 0.08, f + 0.10), A.H(0, e.y + 0.08, f + 0.13), A.H(0.14, e.y + 0.08, f + 0.10), r(0.09), r(0.09), c)
        default: break
        }
    }
    private mutating func neck() {
        let ax = A.neckAxis, u = A.side, v = nrm(cross(u, ax)), R = A.neckR, s0 = dot(v, A.fwd) >= 0 ? 1.0 : -1, front = v * s0, p = A.neck, W = A.wind, q = R / 12, down = V(0, -1, 0)
        switch w.neck {
        case "scarf": let c = tint("neck", 0xC8202B); ring(p, u * R, front * R, 2.7 * q, c, Stuff.stripes, 0xF4F1EA); ring(p - ax * 2.2 * q, u * (R * 1.03), front * (R * 1.03), 2.4 * q, c, Stuff.stripes, 0xF4F1EA); let k = p + front * (R + 1.5 * q) + u * (4 * q) - ax * q; for (dx, l) in [(0.6, 15.0), (3.4, 11.5)] { let e = k + down * (l * q) + u * (dx * q) + front * (1.2 * q) + W * (9 * q); tube(k, k + down * (l * 0.5 * q) + front * (2.2 * q) + W * (2 * q), e, 2.3 * q, 2.7 * q, c, Stuff.stripes, 0xF4F1EA) }
        case "bell": ring(p, u * R, front * R, 1.5 * q, tint("neck", 0xC8202B)); let b = p + front * (R + 1.8 * q) - ax * (2.6 * q) + W * (3 * q); ball(b, u * (2.9 * q), ax * (2.9 * q), front * (2.9 * q), 0xF0B429, Stuff.metal); ring(b, u * (2.9 * q), front * (2.9 * q), 0.45 * q, 0xB57F12, Stuff.metal); ball(b + front * (2.6 * q) - ax * (0.9 * q), u * (0.6 * q), ax * (0.9 * q), front * (0.6 * q), 0x3A2A08)
        case "bowtie": let c = tint("neck", 0xB3202C), b = p + front * (R + 2.2 * q); ring(p, u * R, front * R, 0.9 * q, c); for s in [1.0, -1] { ball(b + u * (s * 4.1 * q), u * (4.0 * q), ax * (2.9 * q) , front * (1.4 * q), c) }; ball(b + front * (0.7 * q), u * (1.5 * q), ax * (1.7 * q), front * (1.3 * q), c)
        case "ruff": let c = tint("neck", 0x6C2BA8); for i in 0..<14 { let a = Double(i) / 14 * TAU, d = u * cos(a) + front * sin(a), e = p + d * (R + 5.2 * q) - ax * (3.6 * q) + W * (2.5 * q); tube(p + d * (R - 1 * q), p + d * (R + 2.6 * q), e, 3.0 * q, 0.6 * q, i % 2 == 0 ? c : 0x3FA34D); ball(e, u * (0.95 * q), ax * (0.95 * q), front * (0.95 * q), 0xF2C230, Stuff.metal) }
        case "bandana": let c = tint("neck", 0xD8372F); ring(p, u * R, front * R, 1.7 * q, c, Stuff.dots, 0xFFFFFF); ball(p + front * (R + 0.6 * q) - ax * (3.8 * q) + W * (1.5 * q), u * (6.6 * q), ax * (5.4 * q) - front * (1.4 * q), front * (1.1 * q), c, Stuff.dots, 0xFFFFFF)
        case "pearls": let c = tint("neck", 0xF4EFE6); for i in 0..<20 { let a = Double(i) / 20 * TAU, d = u * cos(a) + front * sin(a); ball(p + d * (R + 0.7 * q) - ax * ((0.5 + 0.5 * sin(a)) * 2.6 * q), u * (1.45 * q), ax * (1.45 * q), front * (1.45 * q), c, Stuff.metal) }
        default: break
        }
    }
    private mutating func back() {
        let B = A.back, X = A.side, R = A.bodyR, sp = nrm(A.pelvis - A.chest), W = A.bodyWind, flap = sin(A.time * 2.4) * 0.10 + clamp(len(W), 0, 0.8) * 0.35, root = lerp(A.chest, A.pelvis, 0.12) + B * (R * 0.92), lie = clamp(B.y), hi = mix(0.42, 1.12, lie), s0 = mix(-0.85, 0.25, lie) // sitting up, the wings open to the sides
        switch w.back {
        case "cape": let c = tint("back", 0xB3202C); cloth(A.neck - A.neckAxis * 1.5, A.pelvis + sp * 9 + W * 13, B * (R + 1.8), X * (R + 1.8), spread: 1.25, c, 0xF0C24A); let v = nrm(cross(X, A.neckAxis)), fr = dot(v, A.fwd) >= 0 ? v : v * -1, q = A.neckR / 12; ring(A.neck - A.neckAxis * 1.5, X * A.neckR, fr * A.neckR, 1.3 * q, c); ball(A.neck - A.neckAxis * 1.5 + fr * (A.neckR + 1.2 * q), X * (1.9 * q), A.neckAxis * (1.9 * q), fr * (1.2 * q), 0xF0B429, Stuff.metal)
        case "angel": let c = tint("back", 0xF8F6F1); for s in [1.0, -1] { for i in 0..<9 { let k = Double(i) / 8, a = mix(hi, -0.10, k) + flap * (1 - k * 0.3), l = mix(30, 15, k), d = nrm(X * (s * cos(a)) + B * sin(a) + sp * mix(s0, 0.90, k)), n = nrm(cross(d, sp), B), q = root + X * (s * 3.5) + sp * (1.5 * k * 5); ball(q + d * (l * 0.55), d * (l * 0.55), cross(n, d) * 3.3, n * 0.9, c, Stuff.fluff) }; ball(root + X * (s * 6) + B * 3, nrm(X * s + B * 0.8) * 8, sp * 4, nrm(cross(sp, X * s + B * 0.8)) * 2.2, c, Stuff.fluff) }
        case "devil": let c = tint("back", 0xA8182A), k: UInt32 = 0x3A0D14
            for s in [1.0, -1] {
                let q = root + X * (s * 3), el = q + (X * (s * mix(0.8, 0.6, lie)) + B * (mix(0.35, 1.0, lie) + flap) - sp * (0.7 * (1 - lie))) * 9; tube(q, lerp(q, el, 0.5), el, 1.4, 1.1, k); var last = V()
                for i in 0..<4 { let t = Double(i) / 3, a = mix(hi, -0.45, t) + flap, d = nrm(X * (s * cos(a)) + B * sin(a) + sp * mix(s0 * 0.9, 1.0, t)), e = el + d * mix(27, 17, t); tube(el, lerp(el, e, 0.5) + B * 0.8, e, 0.9, 0.2, k); if i > 0 { skin(el, last, e, c) }; last = e }
                skin(el, last, root + sp * 13 + X * (s * 2), c); skin(el, root + sp * 13 + X * (s * 2), q, c)
            }
        case "butterfly": let c = tint("back", 0xF28A1E); for s in [1.0, -1] { for (a, l, wd, sl) in [(hi - 0.15, 15.0, 9.5, mix(-0.75, -0.15, lie)), (0.15, 11.0, 7.5, 0.75)] { let d = nrm(X * (s * cos(a + flap)) + B * sin(a + flap) + sp * sl), n = nrm(cross(d, sp), B), v = cross(n, d), q = root + X * (s * 2) + d * l; ball(q, d * l, v * wd, n * 0.55, 0x1C1512); ball(q, d * (l * 0.84), v * (wd * 0.80), n * 0.75, c, Stuff.dots, 0xFFF3C4) } }
        default: break
        }
    }
    /// The colours and pattern of the clothes: colour 1 (w: pattern), colour 2, trim.
    static func suit(_ w: Wear) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)? {
        func c(_ h: UInt32, _ k: Double) -> SIMD4<Float> { let v = lin(h); return .init(Float(v.x), Float(v.y), Float(v.z), Float(k)) }; let t = w.colors["body"]
        switch w.body {
        case "sweater": return (c(t ?? 0xB81D28, 1), c(0xF4F1EA, 1), c(0x2E7D3A, 0)); case "plain": return (c(t ?? 0x2F7FBF, 0), c(0xFFFFFF, 1), c(t ?? 0x2F7FBF, 0)); case "stripes": return (c(t ?? 0x1F3A6E, 2), c(0xF6F4EE, 1), c(t ?? 0x1F3A6E, 0)); case "jester": return (c(t ?? 0x6C2BA8, 3), c(0x3FA34D, 1), c(0xF2C230, 0))
        case "tux": return (c(t ?? 0x16161B, 4), c(0xF8F6F2, 1), c(t ?? 0x16161B, 0)); case "hero": return (c(t ?? 0x1F4FB8, 0), c(0xFFFFFF, 1), c(0xF2C230, 0)); case "bee": return (c(t ?? 0xF2B81E, 2), c(0x1C1612, 1), c(0x1C1612, 0)); case "dots": return (c(t ?? 0x8FC7E8, 5), c(0xFFFFFF, 1), c(0xFFFFFF, 0)); case "hearts": return (c(t ?? 0xF2559A, 6), c(0xFFFFFF, 1), c(0xF6F4EE, 0))
        default: return nil }
    }
}
