import Foundation
import CryptoKit

struct CopyItem {
    let source: URL
    let destination: URL
    let size: Int64
    let date: Date
}

final class CancelToken {
    private let lock = NSLock()
    private var _cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }
    func cancel() { lock.lock(); _cancelled = true; lock.unlock() }
}

enum CopyError: LocalizedError {
    case cancelled
    case mismatch(String)

    var errorDescription: String? {
        switch self {
        case .cancelled: return "Copy stopped."
        case .mismatch(let name): return "Checksum mismatch on \(name). The card is NOT safe to format."
        }
    }
}

/// Copies files, hashing them on the way in and then reading the copy back from
/// disk (bypassing the cache) to make sure it matches the card byte for byte.
enum Copier {
    static let chunkSize = 8 * 1024 * 1024

    /// progress: (files done, bytes done, current file name)
    static func run(items: [CopyItem], logURL: URL, token: CancelToken,
                    progress: @escaping (Int, Int64, String) -> Void) throws {
        let fm = FileManager.default
        var bytesDone: Int64 = 0
        var lastReport = Date.distantPast
        var log = "source,destination,bytes,sha256,result\n"

        func report(_ done: Int, _ name: String, force: Bool = false) {
            let now = Date()
            if force || now.timeIntervalSince(lastReport) > 0.2 {
                lastReport = now
                progress(done, bytesDone, name)
            }
        }

        for (i, item) in items.enumerated() {
            if token.isCancelled { throw CopyError.cancelled }
            report(i, item.source.lastPathComponent, force: true)
            try fm.createDirectory(at: item.destination.deletingLastPathComponent(), withIntermediateDirectories: true)

            var dest = item.destination
            var result = "copied"
            var hash = ""

            // Same name already there? Skip it if identical, otherwise pick a new name.
            if fm.fileExists(atPath: dest.path) {
                let existingSize = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? -1
                if existingSize == item.size,
                   let a = try? hashFile(item.source, token: token),
                   let b = try? hashFile(dest, token: token), a == b {
                    hash = a
                    result = "already there"
                } else {
                    dest = uniqueURL(for: dest)
                }
            }

            if hash.isEmpty {
                hash = try copyVerified(item.source, to: dest, token: token) { n in
                    bytesDone += Int64(n)
                    report(i, item.source.lastPathComponent)
                }
                try? fm.setAttributes([.creationDate: item.date, .modificationDate: item.date], ofItemAtPath: dest.path)
            } else {
                bytesDone += item.size
            }
            log += "\"\(item.source.path)\",\"\(dest.path)\",\(item.size),\(hash),\(result)\n"
        }
        report(items.count, "", force: true)

        // Keep a record of what was copied and the checksums.
        try? FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? log.write(to: logURL, atomically: true, encoding: .utf8)
    }

    static func copyVerified(_ src: URL, to dst: URL, token: CancelToken, onBytes: (Int) -> Void) throws -> String {
        let fm = FileManager.default
        let partial = dst.deletingLastPathComponent().appendingPathComponent(".\(dst.lastPathComponent).partial")
        if fm.fileExists(atPath: partial.path) { try fm.removeItem(at: partial) }
        guard fm.createFile(atPath: partial.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: partial.path])
        }

        var hasher = SHA256()
        do {
            let input = try FileHandle(forReadingFrom: src)
            let output = try FileHandle(forWritingTo: partial)
            defer { try? input.close(); try? output.close() }
            while true {
                if token.isCancelled { throw CopyError.cancelled }
                let data: Data = try autoreleasepool { try input.read(upToCount: chunkSize) ?? Data() }
                if data.isEmpty { break }
                hasher.update(data: data)
                try output.write(contentsOf: data)
                onBytes(data.count)
            }
            try output.synchronize()
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }

        let sourceHash = hex(hasher.finalize())
        let copyHash: String
        do { copyHash = try hashFile(partial, token: token, noCache: true) }
        catch { try? fm.removeItem(at: partial); throw error }

        guard sourceHash == copyHash else {
            try? fm.removeItem(at: partial)
            throw CopyError.mismatch(src.lastPathComponent)
        }
        try fm.moveItem(at: partial, to: dst)
        return sourceHash
    }

    static func hashFile(_ url: URL, token: CancelToken, noCache: Bool = false) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        if noCache { _ = fcntl(h.fileDescriptor, F_NOCACHE, 1) }
        var hasher = SHA256()
        while true {
            if token.isCancelled { throw CopyError.cancelled }
            let data: Data = try autoreleasepool { try h.read(upToCount: chunkSize) ?? Data() }
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hex(hasher.finalize())
    }

    static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    static func uniqueURL(for url: URL) -> URL {
        let fm = FileManager.default
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 1
        var candidate = url
        while fm.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base)_\(n)" : "\(base)_\(n).\(ext)"
            candidate = url.deletingLastPathComponent().appendingPathComponent(name)
            n += 1
        }
        return candidate
    }
}
