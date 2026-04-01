import Foundation
import os.log

/// Thread-safe file logger
final class Log {
    static let shared = Log()
    private let logPath = "/tmp/voiceinput.log"
    private let queue = DispatchQueue(label: "voiceinput.log", qos: .utility)
    
    private init() {
        // Clear on startup
        FileManager.default.createFile(atPath: logPath, contents: nil)
    }
    
    func info(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        queue.async {
            if let fh = FileHandle(forWritingAtPath: self.logPath) {
                fh.seekToEndOfFile()
                if let data = line.data(using: .utf8) {
                    fh.write(data)
                }
                fh.closeFile()
            }
        }
    }
}
