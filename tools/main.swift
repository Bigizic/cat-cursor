import AppKit
// Draws the app icon with the app's own cat. Run by tools/make-icon.sh; the result is kept in Resources/AppIcon.icns.
let out = CommandLine.arguments[1]
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!, k = Double(px) / 1024
    c.translateBy(x: 0, y: Double(px)); c.scaleBy(x: k, y: -k); let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: rgb(0, 0.3)); c.addPath(tile); c.setFillColor(rgb(0xF2B93B)); c.fillPath(); c.restoreGState()
    c.addPath(tile); c.clip(); c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [rgb(0xFBD36B), rgb(0xEFA92E)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    var p = Clip.sit.pose(0.1); p.root.yaw = -0.35; Rig().draw(c, p, x: 480, y: 800, scale: 6.6, density: k)
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/icon_\(name).png"))
}
