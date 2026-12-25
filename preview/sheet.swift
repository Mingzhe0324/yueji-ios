// Usage: sheet.swift video.mp4 out.jpg framesPerSecond from to [span]. Draws the video's frames side by side in one
// picture. With a span, it first looks for the moment the picture starts to change and draws that long from there.
// With a folder after the span, the same seconds are also written there as single pictures, twelve for each second.
import AVFoundation
import AppKit
let a = CommandLine.arguments
let asset = AVURLAsset(url: URL(fileURLWithPath: a[1]))
let fps = Double(a[3]) ?? 4, from = Double(a[4]) ?? 0, to = Double(a[5]) ?? 99
let semaphore = DispatchSemaphore(value: 0)
var length = 0.0
Task { length = (try? await asset.load(.duration).seconds) ?? 0; semaphore.signal() }
semaphore.wait()
let generator = AVAssetImageGenerator(asset: asset)
generator.appliesPreferredTrackTransform = true
generator.requestedTimeToleranceBefore = CMTime(seconds: 0.01, preferredTimescale: 600)
generator.requestedTimeToleranceAfter = CMTime(seconds: 0.01, preferredTimescale: 600)
generator.maximumSize = CGSize(width: 0, height: 560)
/// A small grey copy, to tell whether anything moved. The clock's strip at the top is left out.
func grey(_ image: CGImage) -> [UInt8] {
    let w = 46, h = 100
    var pixels = [UInt8](repeating: 0, count: w * h)
    let small = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    small.interpolationQuality = .medium
    small.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return Array(pixels[(w * 6)...])
}
var start = from, end = min(length, to)
if a.count > 6, let span = Double(a[6]) {
    var last: [UInt8]?
    var at = from
    while at < end {
        if let image = try? generator.copyCGImage(at: CMTime(seconds: at, preferredTimescale: 600), actualTime: nil) {
            let now = grey(image)
            if let last, zip(last, now).contains(where: { abs(Int($0) - Int($1)) > 6 }) { break }
            last = now
        }
        at += 1.0 / 30
    }
    print(at < end ? String(format: "moves %.2fs after the window starts", at - from) : "nothing moves", terminator: "; ")
    start = max(0, at < end ? at - 0.07 : from); end = min(length, start + span)
}
var frames: [CGImage] = []
var t = start
while t < end, frames.count < 48 {
    if let image = try? generator.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) { frames.append(image) }
    t += 1 / fps
}
print("video \(String(format: "%.1f", length))s, \(frames.count) frames")
guard let first = frames.first else { exit(1) }
let columns = min(8, frames.count), rows = (frames.count + columns - 1) / columns
let w = first.width, h = first.height
let context = CGContext(data: nil, width: columns * w, height: rows * h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
for (i, frame) in frames.enumerated() {
    context.draw(frame, in: CGRect(x: (i % columns) * w, y: (rows - 1 - i / columns) * h, width: w, height: h))
}
if a.count > 7 {
    try? FileManager.default.createDirectory(atPath: a[7], withIntermediateDirectories: true)
    generator.maximumSize = CGSize(width: 0, height: 900)
    var at = start, number = 0
    while at < end, number < 110 {
        if let image = try? generator.copyCGImage(at: CMTime(seconds: at, preferredTimescale: 600), actualTime: nil) {
            try? NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8])?
                .write(to: URL(fileURLWithPath: a[7] + String(format: "/%03d.jpg", number)))
        }
        number += 1; at += 1.0 / 12
    }
}
let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.7])!.write(to: URL(fileURLWithPath: a[2]))
