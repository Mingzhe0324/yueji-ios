
/// The preview's stopwatch; never part of the app. It tells the recorder on the Mac when a motion begins.
enum PreviewMarks {
    static let slow: Double = { let value = UserDefaults.standard.double(forKey: "previewSlow"); return value > 0 ? value : 1 }()
    private static var counts: [String: Int] = [:]
    static func mark(_ name: String) {
        counts[name, default: 0] += 1
        write("MOTION|" + name + String(counts[name] ?? 1) + "|" + String(format: "%.3f", Date().timeIntervalSince1970) + "\n")
    }
    /// What a bank card does, and when.
    static func card(_ event: String, _ id: String) { write("MOTIONCARD|" + event + "|" + id + "|" + String(format: "%.3f", Date().timeIntervalSince1970) + "\n") }
    /// A remark for the log, without a sheet of frames.
    static func note(_ words: String) { write("MOTIONNOTE|" + words + "\n") }
    private static func write(_ line: String) {
        let path = "/tmp/motionapp.txt"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else { try? line.write(toFile: path, atomically: false, encoding: .utf8) }
    }
}
