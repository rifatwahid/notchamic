import Foundation

/// Reads the lines added to a growing log file, a piece at a time.
///
/// The logs of a busy fortnight are hundreds of megabytes. Reading whole files, and leaving
/// what `JSONSerialization` creates until the end, kept most of that in memory.
enum LogLines {
    private static let pieceSize = 1 << 20

    /// Calls `body` with every complete line from `offset` on and returns where the next read
    /// starts. A last line that is still being written is left for that next read.
    static func read(_ url: URL, from offset: UInt64, body: (Data) -> Void) -> UInt64 {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return offset }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil else { return offset }

        var next = offset
        /// The start of a line whose end has not been read yet.
        var rest = Data()
        var isAtEnd = false
        while !isAtEnd {
            autoreleasepool {
                guard let piece = try? handle.read(upToCount: pieceSize), !piece.isEmpty else {
                    isAtEnd = true
                    return
                }
                guard let newline = piece.lastIndex(of: 0x0A) else {
                    rest.append(piece)
                    return
                }
                let lines = rest + piece[piece.startIndex...newline]
                rest = Data(piece[piece.index(after: newline)...])
                next += UInt64(lines.count)
                for line in lines.split(separator: 0x0A, omittingEmptySubsequences: true) { body(line) }
            }
        }
        return next
    }
}

/// Numbers from log files can be anything, and must neither overflow nor crash.
extension Int {
    init(logged value: Any?) { self = Swift.min(Swift.max(value as? Int ?? 0, 0), 1_000_000_000_000) }
}

extension Double {
    /// A share from 0 to 100.
    var asPercent: Double { isFinite ? Swift.min(Swift.max(self, 0), 100) : 0 }
}

/// Tokens per day for the last seven days, the last one being today.
enum UsageWeek {
    static func totals(of entries: [(date: Date, tokens: Int)], now: Date) -> [(day: Date, tokens: Int)] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let perDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        return (0..<7).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (day, (perDay[day] ?? []).reduce(0) { $0 + $1.tokens })
        }
    }
}

enum LogFiles {
    /// The `.jsonl` files below `root` that were written to since `date`, with their size.
    static func changed(in root: URL, since date: Date) -> [(url: URL, size: UInt64)] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return [] }
        return files.compactMap { file in
            guard let url = file as? URL, url.pathExtension == "jsonl", let values = try? url.resourceValues(forKeys: keys),
                  let modified = values.contentModificationDate, modified >= date, let size = values.fileSize else { return nil }
            return (url, UInt64(size))
        }
    }
}
