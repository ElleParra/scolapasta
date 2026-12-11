import Foundation

/// User settings, saved in UserDefaults.
/// Only the video folder is required. Photo and client folders are optional:
/// - no photo folder: each shoot gets "Video" and "Photos" subfolders
/// - no client folders: the Personal / Client switch is hidden
struct OffloadSettings: Codable, Equatable {
    var personalVideo: String = ""
    var personalPhoto: String = ""
    var clientVideo: String = ""
    var clientPhoto: String = ""

    /// Date prefix of the shoot folder, e.g. yy_MM_dd -> 26_11_27_Napoli
    var dateFormat: String = "yy_MM_dd"
    /// Add a camera-model subfolder (e.g. ZV-E1) inside the shoot folder.
    var cameraSubfolder: Bool = false
    /// Folder layouts inside the destination folders (see FolderLayout).
    var personalLayout: String = "{date}_{shoot}"
    var clientLayout: String = "{date}_{shoot}"
    /// Save the checksum log (.csv) inside each shoot folder instead of ~/Library/Logs/Scolapasta.
    var logInShootFolder: Bool = false

    init() {}

    /// Missing keys fall back to defaults, so adding options in updates never wipes saved folders.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = OffloadSettings()
        personalVideo = try c.decodeIfPresent(String.self, forKey: .personalVideo) ?? d.personalVideo
        personalPhoto = try c.decodeIfPresent(String.self, forKey: .personalPhoto) ?? d.personalPhoto
        clientVideo = try c.decodeIfPresent(String.self, forKey: .clientVideo) ?? d.clientVideo
        clientPhoto = try c.decodeIfPresent(String.self, forKey: .clientPhoto) ?? d.clientPhoto
        dateFormat = try c.decodeIfPresent(String.self, forKey: .dateFormat) ?? d.dateFormat
        cameraSubfolder = try c.decodeIfPresent(Bool.self, forKey: .cameraSubfolder) ?? d.cameraSubfolder
        logInShootFolder = try c.decodeIfPresent(Bool.self, forKey: .logInShootFolder) ?? d.logInShootFolder
        personalLayout = try c.decodeIfPresent(String.self, forKey: .personalLayout) ?? d.personalLayout
        clientLayout = try c.decodeIfPresent(String.self, forKey: .clientLayout) ?? d.clientLayout
    }

    var isConfigured: Bool { !Self.trim(personalVideo).isEmpty }
    var hasClientFolders: Bool { !Self.trim(clientVideo).isEmpty || !Self.trim(clientPhoto).isEmpty }

    /// Where files of this kind go. `inPhotosSubfolder` is true when photos fall back
    /// to a video folder and should sit in their own "Photos" folder inside the shoot.
    func destination(client: Bool, photo: Bool) -> (root: URL, inPhotosSubfolder: Bool)? {
        let personal = photo ? [(personalPhoto, false), (personalVideo, true)] : [(personalVideo, false)]
        let clientList = photo ? [(clientPhoto, false), (clientVideo, true)] : [(clientVideo, false)]
        let order = client ? clientList + personal : personal
        for (path, fallback) in order where !Self.trim(path).isEmpty {
            return (URL(fileURLWithPath: Self.trim(path), isDirectory: true), fallback)
        }
        return nil
    }

    func layout(client: Bool) -> String {
        let t = client ? clientLayout : personalLayout
        return FolderLayout.segments(t).isEmpty ? "{date}_{shoot}" : t
    }

    /// True when photos have no folder of their own and share the video folder:
    /// each shoot then gets "Video" and "Photos" subfolders.
    func sharesFolder(client: Bool) -> Bool {
        destination(client: client, photo: true)?.inPhotosSubfolder ?? false
    }

    var allFolders: [URL] {
        [personalVideo, personalPhoto, clientVideo, clientPhoto]
            .map(Self.trim)
            .filter { !$0.isEmpty }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }

    static func load() -> OffloadSettings {
        if let data = UserDefaults.standard.data(forKey: "settings.v3"),
           let s = try? JSONDecoder().decode(OffloadSettings.self, from: data) {
            return s
        }
        return OffloadSettings()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "settings.v3")
        }
    }
}
