import Foundation

/// Reads a pipe a line at a time as the lines arrive, without holding a thread while it waits.
final class LineReader: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    private var pending = Data()

    /// `onLine` is called on the main queue, in order, for each line, and with `nil` once
    /// at the end of the pipe.
    init(_ handle: FileHandle, onLine: @escaping @MainActor (String?) -> Void) {
        self.handle = handle
        handle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            let lines = self.take(data)
            if data.isEmpty {
                handle.readabilityHandler = nil
            }
            DispatchQueue.main.async {
                for line in lines {
                    onLine(line)
                }
                if data.isEmpty {
                    onLine(nil)
                }
            }
        }
    }

    /// The whole lines now read. At the end of the pipe, a last line with no ending counts.
    private func take(_ data: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        pending.append(data)
        var lines: [String] = []
        while let end = pending.firstIndex(of: UInt8(ascii: "\n")) {
            lines.append(String(decoding: pending[pending.startIndex..<end], as: UTF8.self))
            pending = Data(pending[pending.index(after: end)...])
        }
        if data.isEmpty, !pending.isEmpty {
            lines.append(String(decoding: pending, as: UTF8.self))
            pending = Data()
        }
        return lines
    }
}
