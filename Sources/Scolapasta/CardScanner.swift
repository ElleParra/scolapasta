import Foundation
import ImageIO

struct MediaFile: Identifiable, Hashable {
    enum Kind: Hashable { case video, audio, photo, sidecar }

    let id = UUID()
    let url: URL
    let size: Int64
    let date: Date
    let kind: Kind

    var name: String { url.lastPathComponent }
    /// Key used to check whether a copy already exists on the drive.
    var matchKey: String { "\(name.lowercased())|\(size)" }
}

struct CameraCard: Identifiable {
    let id: URL                 // the card's volume URL
    var name: String
    var files: [MediaFile] = []
    var cameraName: String = "Camera"

    var volumeURL: URL { id }
    var mediaFiles: [MediaFile] { files.filter { $0.kind != .sidecar } }
    var hasVideo: Bool { files.contains { $0.kind == .video } }
    var hasPhoto: Bool { files.contains { $0.kind == .photo } }
    var videoCount: Int { files.filter { $0.kind == .video }.count }
    var audioCount: Int { files.filter { $0.kind == .audio }.count }
    var photoCount: Int { files.filter { $0.kind == .photo }.count }
    var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }

    var earliestDate: Date? { mediaFiles.map(\.date).min() }

    /// Number of different calendar days the media on the card was shot on.
    var dayCount: Int {
        let cal = Calendar.current
        return Set(mediaFiles.map { cal.startOfDay(for: $0.date) }).count
    }
}

enum CardScanner {
    static let videoExt: Set<String> = ["mp4", "mov", "mxf", "mts", "m2ts", "avi", "braw", "r3d", "crm", "insv"]
    /// Separate audio (DJI Mic, Osmo cameras, recorders). Always copied with the video.
    static let audioExt: Set<String> = ["wav", "mp3", "aac", "m4a", "aif", "aiff", "flac", "bwf", "opus", "ogg"]
    static let photoExt: Set<String> = ["arw", "jpg", "jpeg", "hif", "heif", "heic", "dng", "cr2", "cr3", "nef", "raf", "rw2", "orf", "png", "insp"]
    static let sidecarExt: Set<String> = ["xml", "xmp", "srt"]
    /// Camera housekeeping folders that never hold footage worth copying (thumbnails, proxies, indexes).
    static let skipFolders: Set<String> = ["THMBNL", "SUB", "AVF_INFO", "CUEUP", "GENERAL", "MISC", "SONY", "UPDATE"]

    static func isCameraCard(_ volume: URL) -> Bool {
        guard volume.path != "/" else { return false }
        let fm = FileManager.default
        return fm.fileExists(atPath: volume.appendingPathComponent("DCIM").path)
            || fm.fileExists(atPath: volume.appendingPathComponent("PRIVATE/M4ROOT").path)
    }

    static func volumeName(_ url: URL) -> String {
        (try? url.resourceValues(forKeys: [.volumeNameKey]))?.volumeName ?? url.lastPathComponent
    }

    static func scan(volume: URL) -> (files: [MediaFile], camera: String) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
        guard let en = fm.enumerator(at: volume, includingPropertiesForKeys: keys,
                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return ([], "Camera")
        }
        var files: [MediaFile] = []
        while let url = en.nextObject() as? URL {
            if skipFolders.contains(url.lastPathComponent.uppercased()) {
                en.skipDescendants()
                continue
            }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let ext = url.pathExtension.lowercased()
            let kind: MediaFile.Kind
            if videoExt.contains(ext) { kind = .video }
            else if audioExt.contains(ext) { kind = .audio }
            else if photoExt.contains(ext) { kind = .photo }
            else if sidecarExt.contains(ext) { kind = .sidecar }
            else { continue }
            let date = v.creationDate ?? v.contentModificationDate ?? Date()
            files.append(MediaFile(url: url, size: Int64(v.fileSize ?? 0), date: date, kind: kind))
        }
        // Keep a sidecar (.xml/.xmp/.srt) only if it belongs to a clip or photo next to it,
        // e.g. C0001M01.XML for C0001.MP4. Card-wide camera files such as Sony's
        // MEDIAPRO.XML (the camera's clip index) are left alone.
        var mediaBases: [String: [String]] = [:]
        for f in files where f.kind != .sidecar {
            let dir = f.url.deletingLastPathComponent().path
            mediaBases[dir, default: []].append(f.url.deletingPathExtension().lastPathComponent.uppercased())
        }
        files.removeAll { f in
            guard f.kind == .sidecar else { return false }
            let name = f.url.deletingPathExtension().lastPathComponent.uppercased()
            let bases = mediaBases[f.url.deletingLastPathComponent().path] ?? []
            return !bases.contains { name.hasPrefix($0) }
        }
        files.sort { $0.url.path < $1.url.path }
        return (files, detectCamera(files))
    }

    // MARK: Camera model

    static let friendlyNames: [String: String] = [
        "ILCE-6700": "a6700", "ZV-E1": "ZV-E1", "ILME-FX3": "FX3", "ILME-FX30": "FX30",
        "ILCE-7M4": "A7 IV", "ILCE-7SM3": "A7S III", "ILCE-7M3": "A7 III", "ILCE-6400": "a6400",
        "ILCE-6600": "a6600", "ZV-E10": "ZV-E10", "ZV-E10M2": "ZV-E10 II", "ILCE-7CM2": "A7C II",
    ]

    static func friendly(_ model: String) -> String {
        friendlyNames[model.uppercased()] ?? friendlyNames[model] ?? model
    }

    static func detectCamera(_ files: [MediaFile]) -> String {
        // Sony video: the XML sidecar next to each clip names the camera.
        for f in files where f.kind == .sidecar && f.url.pathExtension.lowercased() == "xml" {
            if let text = try? String(contentsOf: f.url, encoding: .utf8),
               let r = text.range(of: #"modelName="([^"]+)""#, options: .regularExpression) {
                let match = String(text[r])
                let model = match.replacingOccurrences(of: "modelName=", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                return friendly(model)
            }
        }
        // Photos: read the camera model from EXIF.
        for f in files.prefix(200) where f.kind == .photo {
            if let src = CGImageSourceCreateWithURL(f.url as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
               let model = tiff[kCGImagePropertyTIFFModel] as? String {
                return friendly(model.trimmingCharacters(in: .whitespaces))
            }
        }
        // DJI cameras and drones name their files DJI_…
        if files.contains(where: { $0.name.uppercased().hasPrefix("DJI_") }) { return "DJI" }
        return "Camera"
    }
}

/// Names and sizes of every file already under the projects folder, used to tell
/// which card files are not on the drive yet.
struct DestinationIndex {
    let keys: Set<String>

    /// Indexes every file under the given folders (folders that don't exist are skipped).
    static func build(roots: [URL]) -> DestinationIndex {
        let fm = FileManager.default
        var keys = Set<String>()
        let rk: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        for root in roots where fm.fileExists(atPath: root.path) {
            guard let en = fm.enumerator(at: root, includingPropertiesForKeys: rk, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            while let url = en.nextObject() as? URL {
                guard let v = try? url.resourceValues(forKeys: Set(rk)), v.isRegularFile == true else { continue }
                keys.insert("\(url.lastPathComponent.lowercased())|\(Int64(v.fileSize ?? 0))")
            }
        }
        return DestinationIndex(keys: keys)
    }

    func contains(_ f: MediaFile) -> Bool { keys.contains(f.matchKey) }
}
