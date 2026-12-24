
/// The preview's stopwatch; never part of the app. It tells the recorder on the Mac when a motion begins.
enum PreviewMarks {
    static let slow: Double = { let value = UserDefaults.standard.double(forKey: "previewSlow"); return value > 0 ? value : 1 }()
    private static var counts: [String: Int] = [:]
    static func mark(_ name: String) {
        counts[name, default: 0] += 1
        let line: String = "MOTION|" + name + String(counts[name] ?? 1) + "|" + String(format: "%.3f", Date().timeIntervalSince1970) + "\n"
        let path = "/tmp/motionapp.txt"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else { try? line.write(toFile: path, atomically: false, encoding: .utf8) }
    }
}
