import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppMover.offerToMoveIfNeeded()
    }
}

/// If Scolapasta is opened from the installer window or Downloads instead of
/// Applications, it can't be found in Finder or Spotlight and vanishes when the
/// installer is ejected. Offer to move it into Applications and restart from there.
@MainActor
enum AppMover {
    static let skipKey = "dontAskToMoveToApplications"

    static func offerToMoveIfNeeded() {
        let fm = FileManager.default
        let path = Bundle.main.bundlePath
        let home = fm.homeDirectoryForCurrentUser.path
        if path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/") { return }
        if path.contains("/build/") { return }                    // a developer build
        if UserDefaults.standard.bool(forKey: skipKey) { return }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Move Scolapasta to your Applications folder?"
        alert.informativeText = "It's running from the installer or your Downloads right now, so you won't find it in Finder or Spotlight, and it disappears when the installer is closed."
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not now")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don't ask again"
        let response = alert.runModal()
        if alert.suppressionButton?.state == .on {
            UserDefaults.standard.set(true, forKey: skipKey)
        }
        guard response == .alertFirstButtonReturn else { return }

        let name = Bundle.main.bundleURL.lastPathComponent
        let targets = [
            URL(fileURLWithPath: "/Applications").appendingPathComponent(name),
            URL(fileURLWithPath: home + "/Applications").appendingPathComponent(name),
        ]
        for dest in targets {
            do {
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }
                try fm.copyItem(at: Bundle.main.bundleURL, to: dest)
                clearDownloadFlag(dest)
                relaunch(dest)
                return
            } catch {
                continue // e.g. no permission for /Applications: try the user's own Applications folder
            }
        }

        let fail = NSAlert()
        fail.messageText = "Couldn't move it automatically"
        fail.informativeText = "Open the Scolapasta installer and drag Scolapasta onto the Applications folder."
        fail.runModal()
    }

    /// The person already chose to open this app, so the moved copy shouldn't ask again.
    static func clearDownloadFlag(_ url: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        p.arguments = ["-dr", "com.apple.quarantine", url.path]
        try? p.run()
        p.waitUntilExit()
    }

    static func relaunch(_ url: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }
}
