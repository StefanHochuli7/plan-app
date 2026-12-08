// Erzeugt das App-Icon von Plan (iPhone und Mac) ohne Fremdwerkzeuge.
// Aufruf im Ordner plan-app:  swift tools/make-icon.swift
// Motiv: vier konzentrische flache Ringe wie im Kreis der App, auf Papier.
// Von aussen nach innen: Tinte, Beere, Glut, Sonne. Grenzen bei 100/76/51/26 % des Radius.
import AppKit
import CoreGraphics

let paper = CGColor(srgbRed: 0xF6/255, green: 0xF1/255, blue: 0xE7/255, alpha: 1)
let rings: [(Double, CGColor)] = [
    (1.00, CGColor(srgbRed: 0x1F/255, green: 0x2A/255, blue: 0x44/255, alpha: 1)), // Tinte
    (0.76, CGColor(srgbRed: 0x8E/255, green: 0x3B/255, blue: 0x66/255, alpha: 1)), // Beere
    (0.51, CGColor(srgbRed: 0xE0/255, green: 0x6F/255, blue: 0x35/255, alpha: 1)), // Glut
    (0.26, CGColor(srgbRed: 0xFF/255, green: 0xC9/255, blue: 0x3C/255, alpha: 1)), // Sonne
]
let radiusShare = 0.39   // Radius des Kreises im Verhältnis zur Kantenlänge
let gapShare = 0.012     // feine Papierfuge zwischen den Ringen

func render(_ px: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let s = Double(px), c = s / 2, R = s * radiusShare, gap = s * gapShare
    ctx.setFillColor(paper); ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
    for (i, (share, color)) in rings.enumerated() {
        let r = R * share
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: c - r, y: c - r, width: 2 * r, height: 2 * r))
        if i < rings.count - 1 && px >= 64 {          // Fuge zum nächsten Ring
            let rn = R * rings[i + 1].0 + gap
            ctx.setFillColor(paper)
            ctx.fillEllipse(in: CGRect(x: c - rn, y: c - rn, width: 2 * rn, height: 2 * rn))
        }
    }
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: "Plan/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
var images: [[String: String]] = [["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "icon-ios-1024.png"]]
try render(1024).write(to: dir.appendingPathComponent("icon-ios-1024.png"))
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon-mac-\(pt)@\(scale)x.png"
        try render(pt * scale).write(to: dir.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(pt)x\(pt)", "scale": "\(scale)x", "filename": name])
    }
}
let json: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
    .write(to: dir.appendingPathComponent("Contents.json"))
try #"{"info":{"author":"xcode","version":1}}"#.data(using: .utf8)!
    .write(to: URL(fileURLWithPath: "Plan/Assets.xcassets/Contents.json"))
print("Icon geschrieben nach \(dir.path)")
