// Reads every picture and prints the lines that end in dots: words that did not fit. Usage: ocr FILES…
import AppKit
import Vision
let files = Array(CommandLine.arguments.dropFirst())
var found = [[String]](repeating: [], count: files.count)
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: files.count) { index in
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: files[index]) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US", "zh-Hans"]
    try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    let name = URL(fileURLWithPath: files[index]).deletingPathExtension().lastPathComponent
    var lines: [String] = []
    for one in request.results ?? [] {
        guard let words = one.topCandidates(1).first?.string, words.contains("…") || words.contains("..") else { continue }
        let box = one.boundingBox
        lines.append(name + "|" + words + "|" + String(format: "%.2f,%.2f", box.minX, 1 - box.maxY))
    }
    lock.lock(); found[index] = lines; lock.unlock()
}
for line in found.flatMap({ $0 }) { print(line) }
