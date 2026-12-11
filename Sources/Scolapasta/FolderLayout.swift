import Foundation

/// Folder layouts are templates such as "{client}/{year}/{date}_{shoot}".
/// "/" makes a subfolder. Tags:
///   {client}  client name typed on the Back up screen
///   {shoot}   shoot name typed on the Back up screen
///   {date}    shoot date in the chosen date style (e.g. 26_12_11)
///   {year}    2026      {month}  12
///   {camera}  camera model (e.g. ZV-E1)
enum FolderLayout {
    static let personalPresets = [
        "{date}_{shoot}",
        "{year}/{date}_{shoot}",
        "{year}/{month}/{date}_{shoot}",
    ]
    static let clientPresets = [
        "{date}_{shoot}",
        "{client}/{date}_{shoot}",
        "{client}/{year}/{date}_{shoot}",
        "{year}/{client}/{date}_{shoot}",
    ]
    static let tagHelp = "{client}  {shoot}  {date}  {year}  {month}  {camera}"

    struct Values {
        var client: String
        var shoot: String
        var date: Date
        var dateFormat: String
        var camera: String
    }

    static func segments(_ template: String) -> [String] {
        template.split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func uses(_ template: String, _ tag: String) -> Bool { template.contains(tag) }

    /// The segment that names the shoot: the one with {shoot}, else the last one with {date}, else the last.
    static func shootIndex(_ segs: [String]) -> Int? {
        if let i = segs.lastIndex(where: { $0.contains("{shoot}") }) { return i }
        if let i = segs.lastIndex(where: { $0.contains("{date}") }) { return i }
        return segs.isEmpty ? nil : segs.count - 1
    }

    static func render(_ segment: String, _ v: Values) -> String {
        func fmt(_ f: String) -> String {
            let d = DateFormatter()
            d.dateFormat = f
            return d.string(from: v.date)
        }
        var s = segment
            .replacingOccurrences(of: "{client}", with: v.client)
            .replacingOccurrences(of: "{shoot}", with: v.shoot)
            .replacingOccurrences(of: "{date}", with: fmt(v.dateFormat))
            .replacingOccurrences(of: "{year}", with: fmt("yyyy"))
            .replacingOccurrences(of: "{month}", with: fmt("MM"))
            .replacingOccurrences(of: "{camera}", with: v.camera)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        // An empty tag can leave "26_12_11_" or "__": tidy the separators.
        while s.contains("__") { s = s.replacingOccurrences(of: "__", with: "_") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "_- ").union(.whitespaces))
        return (s == "." || s == "..") ? "" : s
    }

    /// Folder names for a backup. `existingShoot` replaces the shoot segment when the user
    /// picked an existing shoot folder.
    static func components(_ template: String, _ v: Values, existingShoot: String? = nil) -> [String] {
        let segs = segments(template)
        let si = shootIndex(segs)
        return segs.enumerated().compactMap { i, seg in
            if i == si, let existing = existingShoot, !existing.isEmpty { return existing }
            let r = render(seg, v)
            return r.isEmpty ? nil : r
        }
    }

    /// The folders above the shoot folder (where existing shoots live).
    static func parentComponents(_ template: String, _ v: Values) -> [String]? {
        let segs = segments(template)
        guard let si = shootIndex(segs) else { return nil }
        var out: [String] = []
        for seg in segs[..<si] {
            if seg.contains("{client}") && v.client.isEmpty { return nil }
            let r = render(seg, v)
            if !r.isEmpty { out.append(r) }
        }
        return out
    }

    /// Readable example for menus and previews, e.g. "Client Name / 2026 / 26_12_11_Promo".
    static func example(_ template: String, dateFormat: String, client: Bool) -> String {
        let v = Values(client: "Client Name", shoot: client ? "Promo" : "Napoli",
                       date: Date(), dateFormat: dateFormat, camera: "ZV-E1")
        let parts = components(template, v)
        return parts.isEmpty ? "(empty)" : parts.joined(separator: " / ")
    }
}
