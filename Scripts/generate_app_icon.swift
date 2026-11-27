import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("Packaging/AppIcon.iconset", isDirectory: true)
let icnsOutput = root.appendingPathComponent("Packaging/AppIcon.icns")
let appIconSet = root.appendingPathComponent("Packaging/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: appIconSet, withIntermediateDirectories: true)

let macSpecs: [(String, CGFloat)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

let iosSpecs: [(String, CGFloat)] = [
    ("AppIcon-20@2x.png", 40),
    ("AppIcon-20@3x.png", 60),
    ("AppIcon-29@2x.png", 58),
    ("AppIcon-29@3x.png", 87),
    ("AppIcon-40@2x.png", 80),
    ("AppIcon-40@3x.png", 120),
    ("AppIcon-60@2x.png", 120),
    ("AppIcon-60@3x.png", 180),
    ("AppIcon-20-ipad.png", 20),
    ("AppIcon-20-ipad@2x.png", 40),
    ("AppIcon-29-ipad.png", 29),
    ("AppIcon-29-ipad@2x.png", 58),
    ("AppIcon-40-ipad.png", 40),
    ("AppIcon-40-ipad@2x.png", 80),
    ("AppIcon-76-ipad.png", 76),
    ("AppIcon-76-ipad@2x.png", 152),
    ("AppIcon-83_5-ipad@2x.png", 167),
    ("AppIcon-1024.png", 1024)
]

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(red: red, green: green, blue: blue, alpha: alpha)
}

func roundedRect(_ rect: NSRect, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func drawText(_ text: String, in rect: NSRect, size: CGFloat, weight: NSFont.Weight, color textColor: NSColor, alignment: NSTextAlignment = .center) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: textColor,
        .paragraphStyle: paragraph
    ]
    NSString(string: text).draw(in: rect, withAttributes: attributes)
}

func strokeLine(from start: NSPoint, to end: NSPoint, width: CGFloat, color strokeColor: NSColor) {
    strokeColor.setStroke()
    let path = NSBezierPath()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.move(to: start)
    path.line(to: end)
    path.stroke()
}

func drawIcon(size: CGFloat, opaqueBackground: Bool = false) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    let scale = size / 1024
    let bounds = NSRect(x: 0, y: 0, width: size, height: size)

    color(0.08, 0.11, 0.16).setFill()
    if opaqueBackground {
        bounds.fill()
    } else {
        roundedRect(bounds, radius: 220 * scale).fill()
    }

    // A speech balloon and two hand-drawn strokes suggest conversation and こ.
    // The paths are original vector geometry and use no external image or font.
    color(0.10, 0.66, 0.65).setFill()
    roundedRect(NSRect(x: 168 * scale, y: 298 * scale,
                       width: 688 * scale, height: 490 * scale), radius: 135 * scale).fill()
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 310 * scale, y: 326 * scale))
    tail.line(to: NSPoint(x: 250 * scale, y: 196 * scale))
    tail.line(to: NSPoint(x: 443 * scale, y: 304 * scale))
    tail.close()
    tail.fill()

    color(0.98, 0.98, 0.96).setStroke()
    let upper = NSBezierPath()
    upper.lineWidth = 48 * scale
    upper.lineCapStyle = .round
    upper.move(to: NSPoint(x: 374 * scale, y: 618 * scale))
    upper.curve(to: NSPoint(x: 650 * scale, y: 612 * scale),
                controlPoint1: NSPoint(x: 464 * scale, y: 638 * scale),
                controlPoint2: NSPoint(x: 570 * scale, y: 641 * scale))
    upper.stroke()

    let lower = NSBezierPath()
    lower.lineWidth = 48 * scale
    lower.lineCapStyle = .round
    lower.move(to: NSPoint(x: 383 * scale, y: 464 * scale))
    lower.curve(to: NSPoint(x: 654 * scale, y: 410 * scale),
                controlPoint1: NSPoint(x: 335 * scale, y: 391 * scale),
                controlPoint2: NSPoint(x: 547 * scale, y: 373 * scale))
    lower.stroke()

    return image
}

func stripPNGMetadata(_ png: Data) throws -> Data {
    let signature = Data([137, 80, 78, 71, 13, 10, 26, 10])
    guard png.starts(with: signature) else {
        throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid PNG signature"])
    }
    let allowed = Set(["IHDR", "PLTE", "IDAT", "IEND", "sRGB", "gAMA", "cHRM", "tRNS"])
    var result = signature
    var offset = 8
    var sawEnd = false
    while offset + 12 <= png.count {
        let length = png[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
        let end = offset + 12 + length
        guard end <= png.count,
              let type = String(data: png[(offset + 4)..<(offset + 8)], encoding: .ascii) else {
            throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid PNG chunk"])
        }
        if allowed.contains(type) {
            result.append(png[offset..<end])
        } else if let first = type.utf8.first, first & 0x20 == 0 {
            throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unsupported critical PNG chunk"])
        }
        offset = end
        if type == "IEND" {
            sawEnd = true
            break
        }
    }
    guard sawEnd && offset == png.count else {
        throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Incomplete PNG"])
    }
    return result
}

func writePNG(_ image: NSImage, to url: URL, opaque: Bool = false) throws {
    if opaque {
        let width = Int(image.size.width)
        let height = Int(image.size.height)
        guard
            let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else {
            throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not allocate \(url.lastPathComponent)"])
        }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 0.08, green: 0.11, blue: 0.16, alpha: 1))
        context.fill(rect)
        context.draw(cgImage, in: rect)
        guard
            let flattened = context.makeImage(),
            let png = NSBitmapImageRep(cgImage: flattened).representation(using: .png, properties: [:])
        else {
            throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not render \(url.lastPathComponent)"])
        }
        try stripPNGMetadata(png).write(to: url)
        return
    }

    let width = Int(image.size.width)
    let height = Int(image.size.height)
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not render \(url.lastPathComponent)"])
    }
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let resized = context.makeImage(),
          let png = NSBitmapImageRep(cgImage: resized).representation(using: .png, properties: [:]) else {
        throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not render \(url.lastPathComponent)"])
    }
    try stripPNGMetadata(png).write(to: url)
}

for (name, size) in macSpecs {
    try writePNG(drawIcon(size: size), to: iconset.appendingPathComponent(name))
}

for (name, size) in iosSpecs {
    try writePNG(drawIcon(size: size, opaqueBackground: true), to: appIconSet.appendingPathComponent(name), opaque: true)
}

// An ICNS file consists of a big-endian header and typed image chunks.
let entries: [(String, String)] = [
    ("icp4", "icon_16x16.png"), ("icp5", "icon_32x32.png"),
    ("icp6", "icon_32x32@2x.png"), ("ic07", "icon_128x128.png"),
    ("ic08", "icon_256x256.png"), ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png"), ("ic11", "icon_16x16@2x.png"),
    ("ic12", "icon_32x32@2x.png"), ("ic13", "icon_128x128@2x.png"),
    ("ic14", "icon_256x256@2x.png")
]
func bigEndian(_ value: Int) throws -> Data {
    guard let length = UInt32(exactly: value) else {
        throw NSError(domain: "KotobaCoreIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Icon is too large"])
    }
    var encoded = length.bigEndian
    return Data(bytes: &encoded, count: MemoryLayout<UInt32>.size)
}
var chunks = Data()
for (type, name) in entries {
    let png = try Data(contentsOf: iconset.appendingPathComponent(name))
    chunks.append(contentsOf: type.utf8)
    chunks.append(try bigEndian(png.count + 8))
    chunks.append(png)
}
var container = Data("icns".utf8)
container.append(try bigEndian(chunks.count + 8))
container.append(chunks)
try container.write(to: icnsOutput, options: .atomic)
print(icnsOutput.path)
