// Draws the app icon ("capped bars") into an .iconset folder for iconutil.
// Usage: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, 1,
    ])!
}

/// Rounded rect filled with a top-to-bottom gradient.
func fill(_ ctx: CGContext, _ rect: CGRect, radius: CGFloat, top: UInt32, bottom: UInt32) {
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: nil)!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.minY),
                           end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
    ctx.restoreGState()
}

func draw(pixels: Int) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // design space: 1024 grid, origin top-left
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: -CGFloat(pixels) / 1024)

    fill(ctx, CGRect(x: 100, y: 100, width: 824, height: 824), radius: 186, top: 0x2B2F45, bottom: 0x12131A)

    // limit line: five dashes centred on the icon
    for i in 0..<5 {
        let x = 225 + CGFloat(i) * 122
        fill(ctx, CGRect(x: x, y: 305, width: 86, height: 34), radius: 17, top: 0xFFB86B, bottom: 0xFFB86B)
    }
    for (x, y) in [(244, 590), (444, 494), (644, 392)] {
        fill(ctx, CGRect(x: x, y: y, width: 136, height: 780 - y), radius: 40, top: 0xB9CAFF, bottom: 0x5F7DFA)
    }
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try draw(pixels: points).write(to: out.appendingPathComponent("icon_\(points)x\(points).png"))
    try draw(pixels: points * 2).write(to: out.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
