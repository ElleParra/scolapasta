import Foundation
import AppKit
import UserNotifications

enum CardStatus: Equatable {
    case scanning
    case notBackedUp(missingVideo: Int, missingPhoto: Int)
    case copying(done: Int, total: Int, bytesDone: Int64, bytesTotal: Int64, current: String)
    case safe(destination: URL?)
    case failed(String)
}

/// One destination folder in a backup (video or photo side).
struct PlanGroup {
    let label: String       // "Video" or "Photo"
    let root: URL           // e.g. …/01_Footage
    let folder: URL         // e.g. …/01_Footage/26_12_09_Napoli
    let items: [CopyItem]
    let mediaCount: Int
    let exists: Bool
}

struct ShootPlan {
    let folderName: String
    let groups: [PlanGroup]
    var items: [CopyItem] { groups.flatMap(\.items) }
}

/// All state lives here. Every change to @Published values happens on the main thread.
final class AppModel: ObservableObject {
    enum Screen: Equatable { case home, newShoot(URL), settings }

    @Published var cards: [CameraCard] = []
    @Published var status: [URL: CardStatus] = [:]
    @Published var existingFolders: [String] = []
    @Published var existingClients: [String] = []
    @Published var screen: Screen = .home
    @Published var settings: OffloadSettings = .load() {
        didSet { settings.save(); if oldValue.allFolders != settings.allFolders { rescanAll() } }
    }

    private var tokens: [URL: CancelToken] = [:]
    private var lastFolder: [URL: URL] = [:]
    private var observers: [NSObjectProtocol] = []

    init() {
        let nc = NSWorkspace.shared.notificationCenter
        observers.append(nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            self?.volumeMounted(url)
        })
        observers.append(nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            self?.volumeUnmounted(url)
        })
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        for url in mounted { volumeMounted(url) }

        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    // MARK: Destination drive

    var destinationConnected: Bool {
        settings.isConfigured && settings.allFolders.contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    var destinationName: String {
        guard let first = settings.allFolders.first else { return "your drive" }
        let parts = first.pathComponents
        if parts.count > 2, parts[1] == "Volumes" { return parts[2] }
        return CardScanner.volumeName(first)
    }

    var menuIcon: String {
        if status.values.contains(where: { if case .copying = $0 { return true }; return false }) {
            return "arrow.down.circle"
        }
        if status.values.contains(where: { if case .notBackedUp = $0 { return true }; if case .failed = $0 { return true }; return false }) {
            return "sdcard.fill"
        }
        return "sdcard"
    }

    static func isPhotoSide(_ f: MediaFile) -> Bool {
        f.kind == .photo || f.url.pathExtension.lowercased() == "xmp"
    }

    // MARK: Cards

    func volumeMounted(_ url: URL) {
        guard CardScanner.isCameraCard(url) else { return }
        // Never treat the SSD itself as a card.
        if settings.allFolders.contains(where: { $0.path.hasPrefix(url.path + "/") }) { return }
        guard !cards.contains(where: { $0.id == url }) else { return }
        cards.append(CameraCard(id: url, name: CardScanner.volumeName(url)))
        rescan(url, notify: true)
    }

    func volumeUnmounted(_ url: URL) {
        tokens[url]?.cancel()
        cards.removeAll { $0.id == url }
        status[url] = nil
        lastFolder[url] = nil
        if screen == .newShoot(url) { screen = .home }
    }

    func rescanAll() { for c in cards { rescan(c.id, notify: false) } }

    func rescan(_ url: URL, notify: Bool, afterCopy: Bool = false) {
        if !afterCopy { status[url] = .scanning }
        let roots = settings.allFolders
        let driveName = destinationName
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scan = CardScanner.scan(volume: url)
            let index = DestinationIndex.build(roots: roots)
            let missing = scan.files.filter { !index.contains($0) }
            let missingPhoto = missing.filter { Self.isPhotoSide($0) }.count
            let missingVideo = missing.count - missingPhoto
            DispatchQueue.main.async {
                guard let self, let i = self.cards.firstIndex(where: { $0.id == url }) else { return }
                self.cards[i].files = scan.files
                self.cards[i].cameraName = scan.camera
                let name = self.cards[i].name
                if missing.isEmpty && (!scan.files.isEmpty || afterCopy) {
                    self.status[url] = .safe(destination: self.lastFolder[url])
                    if afterCopy {
                        Self.notify(title: "\(name) is safe to format", body: "Every file has a checked copy on \(driveName).")
                    }
                } else {
                    self.status[url] = .notBackedUp(missingVideo: missingVideo, missingPhoto: missingPhoto)
                    if (notify || afterCopy) && !missing.isEmpty {
                        Self.notify(title: afterCopy ? "Copy finished: \(name)" : "\(name) inserted",
                                    body: "\(Self.describe(video: missingVideo, photo: missingPhoto)) not on \(driveName) yet. Don't format.")
                    }
                }
            }
        }
    }

    static func describe(video: Int, photo: Int) -> String {
        var parts: [String] = []
        if video > 0 { parts.append("\(video) video/audio file\(video == 1 ? "" : "s")") }
        if photo > 0 { parts.append("\(photo) photo\(photo == 1 ? "" : "s")") }
        return parts.joined(separator: " and ")
    }

    // MARK: Shoot folders

    func layoutValues(card: CameraCard?, clientName: String, shoot: String, date: Date) -> FolderLayout.Values {
        FolderLayout.Values(client: Self.clean(clientName),
                            shoot: Self.clean(shoot).replacingOccurrences(of: " ", with: "_"),
                            date: date, dateFormat: settings.dateFormat,
                            camera: card?.cameraName ?? "Camera")
    }

    /// Folder names that exist directly inside each destination folder for this kind of shoot.
    private func subfolderNames(client: Bool, below parts: [String]) -> [String] {
        let fm = FileManager.default
        var names = Set<String>()
        for photo in [false, true] {
            guard var dir = settings.destination(client: client, photo: photo)?.root else { continue }
            for p in parts { dir.appendPathComponent(p) }
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for u in items where (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                names.insert(u.lastPathComponent)
            }
        }
        return Array(names)
    }

    /// Existing shoot folders where this backup would go (depends on client and date), newest first.
    func loadExisting(client: Bool, clientName: String, date: Date) {
        let v = layoutValues(card: nil, clientName: clientName, shoot: "", date: date)
        guard let parent = FolderLayout.parentComponents(settings.layout(client: client), v) else {
            existingFolders = []
            return
        }
        existingFolders = subfolderNames(client: client, below: parent)
            .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
    }

    /// Existing client folders (when {client} is the first folder of the layout), A to Z.
    func loadClients(client: Bool) {
        let segs = FolderLayout.segments(settings.layout(client: client))
        guard let first = segs.first, first.contains("{client}") else { existingClients = []; return }
        existingClients = subfolderNames(client: client, below: [])
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func makePlan(card: CameraCard, client: Bool, clientName: String, copyVideo: Bool, copyPhoto: Bool,
                  folderText: String, date: Date) -> ShootPlan? {
        let template = settings.layout(client: client)
        if FolderLayout.uses(template, "{client}") && Self.clean(clientName).isEmpty { return nil }
        let typed = Self.clean(folderText)
        let v = layoutValues(card: card, clientName: clientName, shoot: typed, date: date)
        let comps = FolderLayout.components(template, v, existingShoot: existingFolders.contains(typed) ? typed : nil)
        guard !comps.isEmpty else { return nil }
        let split = settings.sharesFolder(client: client)
        let addCamera = settings.cameraSubfolder && !FolderLayout.uses(template, "{camera}")
        let fm = FileManager.default
        var groups: [PlanGroup] = []

        for photo in [false, true] {
            if photo ? !copyPhoto : !copyVideo { continue }
            let files = card.files.filter { Self.isPhotoSide($0) == photo }
            let mediaCount = files.filter { $0.kind != .sidecar }.count
            guard mediaCount > 0 else { continue }

            guard let dest = settings.destination(client: client, photo: photo) else { continue }
            let root = dest.root
            var dir = comps.reduce(root) { $0.appendingPathComponent($1) }
            if split { dir.appendPathComponent(photo ? "Photos" : "Video") }
            if addCamera { dir.appendPathComponent(card.cameraName) }

            var used = Set<String>()
            var items: [CopyItem] = []
            for f in files {
                var target = dir.appendingPathComponent(f.name)
                // Two card folders can hold the same name (100MSDCF/DSC00001, 101MSDCF/DSC00001).
                if used.contains(target.path.lowercased()) {
                    let parent = f.url.deletingLastPathComponent().lastPathComponent
                    target = dir.appendingPathComponent("\(f.url.deletingPathExtension().lastPathComponent)_\(parent).\(f.url.pathExtension)")
                }
                used.insert(target.path.lowercased())
                items.append(CopyItem(source: f.url, destination: target, size: f.size, date: f.date))
            }
            groups.append(PlanGroup(label: photo ? "Photo" : "Video", root: root, folder: dir,
                                    items: items, mediaCount: mediaCount,
                                    exists: fm.fileExists(atPath: dir.path)))
        }
        return groups.isEmpty ? nil : ShootPlan(folderName: comps.joined(separator: "/"), groups: groups)
    }

    // MARK: Copy

    func startCopy(card: CameraCard, plan: ShootPlan, move: Bool = false) {
        let url = card.id
        let token = CancelToken()
        tokens[url] = token
        let groups = plan.groups
        let total = plan.items.count
        let bytesTotal = plan.items.reduce(Int64(0)) { $0 + $1.size }
        status[url] = .copying(done: 0, total: total, bytesDone: 0, bytesTotal: bytesTotal, current: "")
        lastFolder[url] = groups.first?.folder
        screen = .home
        let cardName = card.name
        let logInShoot = settings.logInShootFolder

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                var doneOffset = 0
                var bytesOffset: Int64 = 0
                for g in groups {
                    let dOff = doneOffset, bOff = bytesOffset
                    try FileManager.default.createDirectory(at: g.folder, withIntermediateDirectories: true)
                    try Copier.run(items: g.items, logURL: AppModel.logURL(for: g, inShootFolder: logInShoot), token: token) { done, bytes, name in
                        DispatchQueue.main.async {
                            guard let self, case .copying? = self.status[url] else { return }
                            self.status[url] = .copying(done: dOff + done, total: total, bytesDone: bOff + bytes,
                                                        bytesTotal: bytesTotal, current: name)
                        }
                    }
                    doneOffset += g.items.count
                    bytesOffset += g.items.reduce(Int64(0)) { $0 + $1.size }
                }
                // Move: every copy above passed its checksum, so remove the originals from the card.
                var failedDeletes = 0
                if move {
                    DispatchQueue.main.async {
                        if let self, case .copying? = self.status[url] {
                            self.status[url] = .copying(done: total, total: total, bytesDone: bytesTotal,
                                                        bytesTotal: bytesTotal, current: "Removing originals from the card…")
                        }
                    }
                    failedDeletes = CardCleaner.remove(plan.items.map(\.source))
                }
                let failed = failedDeletes
                DispatchQueue.main.async {
                    if failed > 0 {
                        Self.notify(title: "\(cardName): \(failed) files not removed",
                                    body: "They're safely copied, but couldn't be deleted from the card. Is the card's lock switch on?")
                    }
                    self?.rescan(url, notify: false, afterCopy: true)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let e = error as? CopyError, case .cancelled = e {
                        self.rescan(url, notify: false)
                    } else {
                        self.status[url] = .failed(error.localizedDescription)
                        Self.notify(title: "Copy failed: \(cardName)", body: error.localizedDescription)
                    }
                }
            }
            DispatchQueue.main.async { self?.tokens[url] = nil }
        }
    }

    func stopCopy(_ url: URL) { tokens[url]?.cancel() }

    // MARK: Checksum logs

    static var logsFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Scolapasta", isDirectory: true)
    }

    /// The log goes in the shoot folder if the user asked for it, otherwise in ~/Library/Logs/Scolapasta.
    static func logURL(for g: PlanGroup, inShootFolder: Bool) -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = f.string(from: Date())
        if inShootFolder {
            return g.folder.appendingPathComponent("_checksums_\(stamp).csv")
        }
        return Self.logsFolder.appendingPathComponent("\(stamp)_\(g.folder.lastPathComponent)_\(g.label).csv")
    }

    // MARK: Helpers

    static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
    }

    static func notify(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}

/// Deletes originals from the card after a verified move, plus the camera's
/// helper files for them (DJI .LRF proxies / .THM, Sony THMBNL thumbnails).
enum CardCleaner {
    static func remove(_ sources: [URL]) -> Int {
        let fm = FileManager.default
        var failed = 0
        for src in sources {
            do { try fm.removeItem(at: src) } catch { failed += 1; continue }
            let base = src.deletingPathExtension().lastPathComponent
            let dir = src.deletingLastPathComponent()
            for ext in ["LRF", "lrf", "THM", "thm"] {
                try? fm.removeItem(at: dir.appendingPathComponent("\(base).\(ext)"))
            }
            if dir.lastPathComponent.uppercased() == "CLIP" {
                let thumbs = dir.deletingLastPathComponent().appendingPathComponent("THMBNL")
                try? fm.removeItem(at: thumbs.appendingPathComponent("\(base)T01.JPG"))
            }
        }
        return failed
    }
}
