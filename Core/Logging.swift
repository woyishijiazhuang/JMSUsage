import Foundation

// MARK: - Logging

let home = FileManager.default.homeDirectoryForCurrentUser
private let logQueue = DispatchQueue(label: "jmsusage.log")
private let logFormatter = ISO8601DateFormatter()

func log(_ message: String) {
    let line = "[\(logFormatter.string(from: Date()))] \(message)\n"
    let url = home.appendingPathComponent("Library/Logs/JMSUsage.log")
    guard let data = line.data(using: .utf8) else { return }
    logQueue.async {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            if let attrs = try? fm.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? NSNumber, size.intValue > 300_000 {
                try? data.write(to: url)
                return
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            }
        } else {
            try? data.write(to: url)
        }
    }
}
