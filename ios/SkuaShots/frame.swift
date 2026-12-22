// frame.swift puts each App Store iPhone shot in a store frame: a headline
// over a plain rounded phone on Skua's dark ground, at 1320 by 2868 pixels.
//
// Usage: swift frame.swift <list> <shot folder> <out folder>
// Each list line names a shot in the shot folder, a tab, then its headline.
// Blank lines and lines starting with # are skipped. Frames are written in
// list order as store-01-<shot>.png and on. A headline that needs more than
// two lines fails the run.
import AppKit
import CoreText
import Foundation

// canvas is the App Store size for the 6.9 inch iPhone.
let canvas = CGSize(width: 1320, height: 2868)
// ground is the storm palette's ground, the app's darkest background.
let ground = CGColor(red: 0.008, green: 0.008, blue: 0.016, alpha: 1)
// body is the storm palette's raised surface, used for the phone's rim.
let body = CGColor(red: 0.07, green: 0.08, blue: 0.12, alpha: 1)
// hair is the thin outline the app draws round its cards.
let hair = CGColor(red: 1, green: 1, blue: 1, alpha: 0.12)
// band is the top strip the headline is centered in.
let band = CGRect(x: 80, y: 0, width: 1160, height: 560)
// phone is the phone's outer shape, centered under the band.
let phoneHeight: CGFloat = 2868 - 560 - 110
let phoneWidth = (phoneHeight * 1320 / 2868).rounded()
let phone = CGRect(x: ((1320 - phoneWidth) / 2).rounded(), y: 560, width: phoneWidth, height: phoneHeight)
// rim is the phone body's width around the screen.
let rim: CGFloat = 22

// Entry is one shot and its headline.
struct Entry {
    // shot is the shot's file name.
    let shot: String
    // headline is the line drawn over the phone.
    let headline: String
}

// fail prints a message to stderr and exits with status 1.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

// entries reads the list file.
func entries(_ path: String) -> [Entry] {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("Cannot read \(path).") }
    return text.split(separator: "\n").compactMap { line in
        let l = line.trimmingCharacters(in: .whitespaces)
        if l.isEmpty || l.hasPrefix("#") { return nil }
        let parts = l.split(separator: "\t", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { fail("Line needs a shot, a tab, and a headline: \(l)") }
        return Entry(shot: parts[0], headline: parts[1].trimmingCharacters(in: .whitespaces))
    }
}

// headline lays the text out centered in the band, at most two lines.
func headline(_ text: String, in ctx: CGContext) {
    let font = NSFont.systemFont(ofSize: 110, weight: .semibold)
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byWordWrapping
    let attr = NSAttributedString(string: text, attributes: [
        .font: font, .foregroundColor: NSColor.white, .paragraphStyle: style,
    ])
    let setter = CTFramesetterCreateWithAttributedString(attr)
    // laid sets the text at a width and reports the frame and its line count.
    func laid(_ width: CGFloat) -> (CTFrame, CGRect, Int) {
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(
            setter, CFRange(location: 0, length: 0), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil)
        let box = CGRect(x: band.midX - width / 2, y: 0, width: width, height: fit.height.rounded(.up))
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: box, transform: nil), nil)
        return (frame, box, CFArrayGetCount(CTFrameGetLines(frame)))
    }
    var (frame, box, lines) = laid(band.width)
    guard lines <= 2 else { fail("Headline needs \(lines) lines: \(text)") }
    // Balance two lines: narrow the box while the text still takes two
    // lines, so no word sits alone on the second.
    if lines == 2 {
        var lo: CGFloat = band.width / 2
        var hi = band.width
        while hi - lo > 2 {
            let mid = (lo + hi) / 2
            if laid(mid).2 <= 2 { hi = mid } else { lo = mid }
        }
        (frame, box, lines) = laid(hi)
    }
    // The context's origin is the bottom left, so the band's top-down middle
    // is flipped here.
    let mid = canvas.height - band.midY
    ctx.saveGState()
    ctx.translateBy(x: 0, y: (mid - box.height / 2).rounded())
    CTFrameDraw(frame, ctx)
    ctx.restoreGState()
}

// draw makes one framed shot.
func draw(_ entry: Entry, from dir: URL) -> CGImage {
    let url = dir.appendingPathComponent(entry.shot)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let shot = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fail("Cannot read \(url.path).") }
    guard let ctx = CGContext(data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fail("Cannot make a canvas.") }
    ctx.setFillColor(ground)
    ctx.fill(CGRect(origin: .zero, size: canvas))
    headline(entry.headline, in: ctx)

    // Flip the phone from top-down to the context's bottom-up origin.
    let outer = CGRect(x: phone.minX, y: canvas.height - phone.maxY, width: phone.width, height: phone.height)
    let outerRadius = phone.width * 0.13
    ctx.addPath(CGPath(roundedRect: outer, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil))
    ctx.setFillColor(body)
    ctx.fillPath()

    let screen = outer.insetBy(dx: rim, dy: rim)
    let screenRadius = outerRadius - rim
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: screen, cornerWidth: screenRadius, cornerHeight: screenRadius, transform: nil))
    ctx.clip()
    // Fill the screen, trimming whichever side is a touch long.
    let scale = max(screen.width / CGFloat(shot.width), screen.height / CGFloat(shot.height))
    let w = CGFloat(shot.width) * scale
    let h = CGFloat(shot.height) * scale
    ctx.interpolationQuality = .high
    ctx.draw(shot, in: CGRect(x: screen.midX - w / 2, y: screen.midY - h / 2, width: w, height: h))
    ctx.restoreGState()

    ctx.addPath(CGPath(roundedRect: outer.insetBy(dx: 1, dy: 1), cornerWidth: outerRadius, cornerHeight: outerRadius,
                       transform: nil))
    ctx.setStrokeColor(hair)
    ctx.setLineWidth(2)
    ctx.strokePath()
    guard let img = ctx.makeImage() else { fail("Cannot finish \(entry.shot).") }
    return img
}

// write saves an image as a PNG.
func write(_ img: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        fail("Cannot write \(url.path).")
    }
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else { fail("Cannot write \(url.path).") }
}

let args = CommandLine.arguments
guard args.count == 4 else { fail("Usage: swift frame.swift <list> <shot folder> <out folder>") }
let list = entries(args[1])
let shots = URL(fileURLWithPath: args[2])
let out = URL(fileURLWithPath: args[3])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (i, e) in list.enumerated() {
    let stem = e.shot.hasPrefix("store-") ? String(e.shot.dropFirst(6)) : e.shot
    let name = String(format: "store-%02d-%@", i + 1, stem)
    write(draw(e, from: shots), to: out.appendingPathComponent(name))
    print(name)
}
