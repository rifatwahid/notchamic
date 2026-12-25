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
