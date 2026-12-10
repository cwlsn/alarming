// Run: swift Scripts/generate_icon.swift Resources/Assets.xcassets/AppIcon.appiconset/icon.png
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, 1])! }
// The app's midnight sky (SkyPalette at minute 0), deep blue at the top and violet at the horizon.
let night = CGGradient(colorsSpace: space, colors: [color(0.04, 0.05, 0.16), color(0.09, 0.09, 0.28), color(0.17, 0.13, 0.40)] as CFArray,
                       locations: [0, 0.55, 1])!
c.drawLinearGradient(night, start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 0, y: 0), options: [])
// A faint glow where the sky meets the horizon.
let glow = CGGradient(colorsSpace: space, colors: [CGColor(colorSpace: space, components: [0.50, 0.30, 0.62, 0.35])!,
                                                   CGColor(colorSpace: space, components: [0.50, 0.30, 0.62, 0])!] as CFArray,
                      locations: nil)!
c.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: -200), startRadius: 0, endCenter: CGPoint(x: 512, y: -200), endRadius: 820,
                     options: [])
// Stars scattered as in the app's night sky: the golden ratio spreads them evenly without a grid,
// with three sizes, varied brightness and a soft halo on a few bright ones. None crowd the clock or the edge.
let center = CGPoint(x: 512, y: 478)
for index in 0..<60 {
    let x = (Double(index) * 0.618034 + 0.05).truncatingRemainder(dividingBy: 1) * 1024
    let y = (Double(index) * 0.414214 + 0.1).truncatingRemainder(dividingBy: 1) * 1024
    // The ears reach further from the center than the face, so the clear space is wider above it.
    let clearance = y > center.y ? 410.0 : 330.0
    guard x > 48, x < 976, y > 48, y < 976, hypot(x - center.x, y - center.y) > clearance else { continue }
    let radius = 2.5 + Double(index % 3) * 2.2
    let brightness = 0.5 + 0.45 * (0.5 + 0.5 * sin(Double(index) * 1.7))
    if index % 3 == 2, brightness > 0.7 {
        let halo = CGGradient(colorsSpace: space, colors: [CGColor(colorSpace: space, components: [1, 1, 1, 0.4 * brightness])!,
                                                           CGColor(colorSpace: space, components: [1, 1, 1, 0])!] as CFArray,
                              locations: nil)!
        c.drawRadialGradient(halo, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y),
                             endRadius: radius * 6, options: [])
    }
    c.setFillColor(CGColor(colorSpace: space, components: [1, 1, 1, brightness])!)
    c.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
}
// An alarm clock at seven: a face, two hands, and cat ears for bells.
// Drawn in its own layer so the hands can be cut out of it, letting the sky show through them.
func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
c.beginTransparencyLayer(auxiliaryInfo: nil)
c.setFillColor(color(1, 1, 1))
c.fillEllipse(in: CGRect(x: center.x - 272, y: center.y - 272, width: 544, height: 544))
// Each ear is a triangle rooted inside the face, its corners rounded by the stroke.
c.setLineCap(.round)
c.setLineJoin(.round)
c.setLineWidth(44)
c.setStrokeColor(color(1, 1, 1))
for side in [-1.0, 1.0] {
    func point(_ degrees: Double, _ radius: Double) -> CGPoint {
        CGPoint(x: center.x + side * radius * cos(radians(degrees)), y: center.y + radius * sin(radians(degrees)))
    }
    c.move(to: point(32, 232))
    c.addLine(to: point(53, 360))
    c.addLine(to: point(74, 232))
    c.closePath()
    c.drawPath(using: .fillStroke)
}
c.setLineWidth(54)
c.setBlendMode(.clear)
c.move(to: CGPoint(x: center.x, y: center.y + 168))
c.addLine(to: center)
c.addLine(to: CGPoint(x: center.x + 122 * cos(radians(240)), y: center.y + 122 * sin(radians(240))))
c.strokePath()
c.endTransparencyLayer()
let data = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
try data.write(to: URL(filePath: CommandLine.arguments[1]))
