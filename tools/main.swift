import AppKit
// Draws the app icon with the app's own furry cat. Run by tools/make-icon.sh; the result is kept in Resources/AppIcon.icns.
let out = CommandLine.arguments[1], fur = Fur()!; var face: CGImage?
var p = Clip.sit.pose(0.1); p.root.yaw = -0.12; p.head.roll = 0.07; p.head.yaw = 0.04; p.head.pitch = -0.10
let N = 2048; for i in 0..<30 { fur.draw(p, dt: 1.0 / 60, x: 0, z: 0, pixels: N, half: 27, offset: (0.5, 41), calm: true, wait: true) { s in guard i == 29 else { return }; s.lock(options: .readOnly, seed: nil); face = CGContext(data: s.baseAddress, width: N, height: N, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.makeImage(); s.unlock(options: .readOnly, seed: nil) } }
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!, k = Double(px) / 1024
    c.scaleBy(x: k, y: k); c.interpolationQuality = .high; let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: rgb(0, 0.3)); c.addPath(tile); c.setFillColor(rgb(0x5FA8A0)); c.fillPath(); c.restoreGState()
    c.addPath(tile); c.clip(); c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [rgb(0xBFE6DC), rgb(0x4E9C98)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: []); c.draw(face!, in: CGRect(x: 100, y: 100, width: 824, height: 824))
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/icon_\(name).png"))
}
