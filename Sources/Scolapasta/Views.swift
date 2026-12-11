import SwiftUI
import AppKit
import ServiceManagement

enum Brand {
    static let appName = "Scolapasta"
    static let tagline = "Drains your camera cards. Safely."
    static let credit = "Made by Elle Parra · @elle_parra"
    static let instagram = URL(string: "https://www.instagram.com/elle_parra/")!
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(Brand.appName).font(.headline)
                Spacer()
                Button { model.screen = .settings } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .help("Settings")
            }
            .padding(14)

            Divider()

            if !model.settings.isConfigured {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Welcome to \(Brand.appName)", systemImage: "hand.wave").font(.subheadline.weight(.semibold))
                    Text("Choose where your videos and photos should go. You can add separate client folders too.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("Choose folders…") { model.screen = .settings }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding(14)
                Divider()
            }

            if model.cards.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "sdcard").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text("Put a card in your reader").font(.subheadline)
                    Text("Sony, Canon, Nikon, Fujifilm, DJI, GoPro and most other cameras are detected automatically.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .padding(.horizontal, 14)
            } else {
                ForEach(model.cards) { card in
                    CardRow(card: card)
                    Divider()
                }
            }

            if model.settings.isConfigured {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Backup drive").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Image(systemName: "externaldrive")
                        Text(model.destinationName).font(.callout)
                        Spacer()
                        Text(model.destinationConnected ? "Connected" : "Not plugged in")
                            .font(.caption)
                            .foregroundStyle(model.destinationConnected ? Color.green : Color.orange)
                    }
                }
                .padding(14)
                Divider()
            }

            HStack {
                Link(Brand.credit, destination: Brand.instagram)
                    .font(.caption)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

struct CardRow: View {
    @EnvironmentObject var model: AppModel
    let card: CameraCard

    var status: CardStatus { model.status[card.id] ?? .scanning }

    var dotColor: Color {
        switch status {
        case .safe: return .green
        case .copying: return .blue
        case .failed: return .red
        case .notBackedUp: return .orange
        case .scanning: return .gray
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Circle().fill(dotColor.gradient).frame(width: 34, height: 34)
                    .overlay(Image(systemName: "sdcard.fill").foregroundStyle(.white).font(.system(size: 14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.name).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            actions
        }
        .padding(14)
    }

    var cameraLine: String {
        card.files.isEmpty ? "" : "\n\(card.cameraName) · \(card.videoCount) clips\(card.audioCount > 0 ? " + \(card.audioCount) audio" : "") · \(card.photoCount) photos · \(AppModel.bytes(card.totalBytes))"
    }

    var subtitle: String {
        switch status {
        case .scanning:
            return "Reading card…"
        case .notBackedUp(let v, let p):
            if card.files.isEmpty { return "No photos or video found on this card." }
            return "\(AppModel.describe(video: v, photo: p)) not on \(model.destinationName) yet. Don't format.\(cameraLine)"
        case .copying:
            return "Copying to \(model.destinationName)… Don't remove the card."
        case .safe:
            return "Everything is on \(model.destinationName). Safe to format.\(cameraLine)"
        case .failed:
            return "Something went wrong. Don't format."
        }
    }

    @ViewBuilder var actions: some View {
        switch status {
        case .scanning:
            ProgressView().controlSize(.small)

        case .notBackedUp:
            if !card.files.isEmpty {
                HStack {
                    Spacer()
                    Button("Rescan") { model.rescan(card.id, notify: false) }
                    Button("Back up…") { model.screen = .newShoot(card.id) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.destinationConnected)
                }
                if !model.settings.isConfigured {
                    Text("Choose your folders in Settings first.")
                        .font(.caption).foregroundStyle(.orange)
                } else if !model.destinationConnected {
                    Text("Plug in \(model.destinationName) to back this card up.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }

        case .copying(let done, let total, let bytesDone, let bytesTotal, let current):
            VStack(alignment: .leading, spacing: 6) {
                Text("Copying \(min(done + 1, total)) of \(total) · \(AppModel.bytes(bytesDone)) of \(AppModel.bytes(bytesTotal))")
                    .font(.caption.weight(.semibold))
                ProgressView(value: Double(bytesDone), total: Double(max(bytesTotal, 1)))
                HStack(alignment: .top) {
                    Text("Each file is checked against the card. \(current)")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Stop") { model.stopCopy(card.id) }
                }
            }

        case .safe(let destination):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Safe to format", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green).font(.callout.weight(.semibold))
                    Spacer()
                    if let destination {
                        Button("Open in Finder") { NSWorkspace.shared.open(destination) }
                    }
                    Button("Eject") { eject() }.buttonStyle(.borderedProminent)
                }
                Text("Every file on this card has a checked copy on \(model.destinationName). Keep a second copy before you format.")
                    .font(.caption)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            }

        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message).font(.caption).foregroundStyle(.red)
                HStack { Spacer(); Button("Try again") { model.rescan(card.id, notify: false) } }
            }
        }
    }

    func eject() {
        do { try NSWorkspace.shared.unmountAndEjectDevice(at: card.id) }
        catch { NSSound.beep() }
    }
}

// MARK: - Back up a card

final class ShootForm: ObservableObject {
    @Published var client = false
    @Published var clientName = ""
    @Published var copyVideo = true
    @Published var copyPhoto = true
    @Published var folderText = ""
    @Published var date = Date()
    @Published var move = false
    @Published var confirmMove = false
}

struct NewShootView: View {
    @EnvironmentObject var model: AppModel
    let card: CameraCard

    @StateObject private var form = ShootForm()
    @FocusState private var nameFocused: Bool
    @FocusState private var clientFocused: Bool

    var useClient: Bool { model.settings.hasClientFolders && form.client }
    var needsClientName: Bool { FolderLayout.uses(model.settings.layout(client: useClient), "{client}") }

    var plan: ShootPlan? {
        model.makePlan(card: card, client: useClient, clientName: form.clientName,
                       copyVideo: form.copyVideo, copyPhoto: form.copyPhoto,
                       folderText: form.folderText, date: form.date)
    }

    var clientSuggestions: [String] {
        guard clientFocused else { return [] }
        let t = form.clientName.trimmingCharacters(in: .whitespaces)
        if model.existingClients.contains(t) { return [] }
        let list = t.isEmpty ? model.existingClients
            : model.existingClients.filter { $0.localizedCaseInsensitiveContains(t) }
        return Array(list.prefix(5))
    }

    func refreshFolders() {
        model.loadClients(client: useClient)
        model.loadExisting(client: useClient, clientName: form.clientName, date: form.date)
    }

    var suggestions: [String] {
        guard nameFocused else { return [] }
        let t = form.folderText.trimmingCharacters(in: .whitespaces)
        if model.existingFolders.contains(t) { return [] }
        let list = t.isEmpty ? model.existingFolders
            : model.existingFolders.filter { $0.localizedCaseInsensitiveContains(t) }
        return Array(list.prefix(5))
    }

    func relativePath(_ g: PlanGroup) -> String {
        let rel = g.folder.path.replacingOccurrences(of: g.root.path + "/", with: "")
        return "\(g.root.lastPathComponent) / \(rel)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Back up \(card.name)").font(.headline)

            if model.settings.hasClientFolders {
                Picker("", selection: $form.client) {
                    Text("Personal").tag(false)
                    Text("Client").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if needsClientName {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Client").font(.caption.weight(.semibold))
                    TextField("e.g. Nakama", text: $form.clientName)
                        .textFieldStyle(.roundedBorder)
                        .focused($clientFocused)
                    ForEach(clientSuggestions, id: \.self) { name in
                        Button {
                            form.clientName = name
                            clientFocused = false
                        } label: {
                            Label(name, systemImage: "person.crop.square.fill").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                        .font(.callout)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Copy").font(.caption.weight(.semibold))
                HStack(spacing: 16) {
                    Toggle(card.audioCount > 0 ? "Video + audio · \(card.videoCount + card.audioCount)" : "Video · \(card.videoCount)", isOn: $form.copyVideo)
                        .disabled(card.videoCount + card.audioCount == 0)
                    Toggle("Photos · \(card.photoCount)", isOn: $form.copyPhoto).disabled(card.photoCount == 0)
                }
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Shoot name").font(.caption.weight(.semibold))
                    TextField(useClient ? "e.g. Cafe Promo" : "e.g. Napoli", text: $form.folderText)
                        .textFieldStyle(.roundedBorder)
                        .focused($nameFocused)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Date").font(.caption.weight(.semibold))
                    DatePicker("", selection: $form.date, displayedComponents: .date).labelsHidden()
                    Text(card.dayCount > 1 ? "Card spans \(card.dayCount) days" : "Taken from the card")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Or add to an existing shoot").font(.caption2).foregroundStyle(.secondary)
                    ForEach(suggestions, id: \.self) { name in
                        Button {
                            form.folderText = name
                            nameFocused = false
                        } label: {
                            Label(name, systemImage: "folder.fill").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                        .font(.callout)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Goes to").font(.caption.weight(.semibold))
                VStack(alignment: .leading, spacing: 6) {
                    if let plan {
                        ForEach(plan.groups, id: \.label) { g in
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(g.label) · \(g.mediaCount) files").font(.caption.weight(.semibold))
                                Text("\(relativePath(g))\(g.exists ? "   · already there" : "   · new")")
                                    .font(.system(.caption, design: .monospaced))
                            }
                        }
                    } else if needsClientName && form.clientName.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Type a client name.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Tick Video or Photos to copy something.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("After copying").font(.caption.weight(.semibold))
                Picker("", selection: $form.move) {
                    Text("Keep on card").tag(false)
                    Text("Delete from card (move)").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if form.move {
                    Text("Files are deleted from the card only after every copy passes its checksum. Sony cameras may then show a \"recover image database\" message: just confirm it, nothing is lost.")
                        .font(.caption2).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("Camera: \(card.cameraName) · \(AppModel.bytes(card.totalBytes)) on card")
                .font(.caption).foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Cancel") { model.screen = .home }
                    .keyboardShortcut(.cancelAction)
                Button(form.move ? "Move" : "Copy") {
                    guard let plan else { return }
                    if form.move { form.confirmMove = true } else { model.startCopy(card: card, plan: plan) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(plan == nil || !model.destinationConnected)
            }
        }
        .padding(14)
        .onAppear {
            form.date = card.earliestDate ?? Date()
            form.copyVideo = card.videoCount + card.audioCount > 0
            form.copyPhoto = card.photoCount > 0
            refreshFolders()
        }
        .alert("Delete the originals from \(card.name)?", isPresented: $form.confirmMove) {
            Button("Cancel", role: .cancel) {}
            Button("Copy, then delete", role: .destructive) {
                if let plan { model.startCopy(card: card, plan: plan, move: true) }
            }
        } message: {
            Text("\(plan?.items.count ?? 0) files will be copied and checked first. Only files whose copy matches will be deleted from the card. This can't be undone.")
        }
        .onChange(of: form.client) { _ in refreshFolders() }
        .onChange(of: form.clientName) { _ in
            model.loadExisting(client: useClient, clientName: form.clientName, date: form.date)
        }
        .onChange(of: form.date) { _ in
            model.loadExisting(client: useClient, clientName: form.clientName, date: form.date)
        }
    }
}

// MARK: - Settings

final class LayoutUI: ObservableObject {
    @Published var personalCustom: Bool
    @Published var clientCustom: Bool
    init(_ s: OffloadSettings) {
        personalCustom = !FolderLayout.personalPresets.contains(s.personalLayout)
        clientCustom = !FolderLayout.clientPresets.contains(s.clientLayout)
    }
}

final class LoginState: ObservableObject {
    @Published var enabled = SMAppService.mainApp.status == .enabled
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var login = LoginState()
    @StateObject private var layoutUI = LayoutUI(OffloadSettings.load())

    let dateFormats = ["yy_MM_dd", "yyyy_MM_dd", "yyyy-MM-dd", "yyMMdd"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { model.screen = .home } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                Text("Settings").font(.headline)
            }

            Text("Choose where your footage goes, then how the folders inside are arranged.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            folderRow("Video folder", "Required", \.personalVideo, optional: false)
            folderRow("Photo folder", "Optional · if empty, each shoot gets Video and Photos subfolders", \.personalPhoto, optional: true)
            folderRow("Client video folder", "Optional · adds a Personal / Client switch", \.clientVideo, optional: true)
            folderRow("Client photo folder", "Optional", \.clientPhoto, optional: true)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Folder layout").font(.caption.weight(.semibold))
                layoutRow(model.settings.hasClientFolders ? "Personal" : nil, \.personalLayout,
                          presets: FolderLayout.personalPresets, client: false, custom: $layoutUI.personalCustom)
                if model.settings.hasClientFolders {
                    layoutRow("Client", \.clientLayout,
                              presets: FolderLayout.clientPresets, client: true, custom: $layoutUI.clientCustom)
                }
                HStack {
                    Text("Date style").font(.caption)
                    Spacer()
                    Picker("", selection: $model.settings.dateFormat) {
                        ForEach(dateFormats, id: \.self) { f in
                            Text(pattern(f)).tag(f)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 230)
                }
                Toggle("Add a camera folder inside each shoot (e.g. ZV-E1)", isOn: $model.settings.cameraSubfolder)
            }
            HStack {
                Toggle("Save checksum log in each shoot folder", isOn: $model.settings.logInShootFolder)
                Spacer()
                Button("Show logs") {
                    try? FileManager.default.createDirectory(at: AppModel.logsFolder, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(AppModel.logsFolder)
                }
                .controlSize(.small)
            }
            .help("A .csv listing every copied file and its SHA-256 checksum. Useful as proof for clients. When off, logs are kept in your Mac's Logs folder.")
            Toggle("Open at login", isOn: $login.enabled)
                .onChange(of: login.enabled) { on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                    catch { NSSound.beep() }
                }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("\(Brand.appName) · \(Brand.tagline)").font(.caption.weight(.semibold))
                Link(Brand.credit, destination: Brand.instagram).font(.caption)
                Text("Free to use, provided as is. Always keep a second backup of footage that matters.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .padding(14)
    }

    /// Full example path for a layout, including the Video/Photos and camera folders.
    func fullExample(_ template: String, client: Bool) -> String {
        var parts = [FolderLayout.example(template, dateFormat: model.settings.dateFormat, client: client)]
        if model.settings.sharesFolder(client: client) { parts.append("Video") }
        if model.settings.cameraSubfolder && !FolderLayout.uses(template, "{camera}") { parts.append("ZV-E1") }
        return parts.joined(separator: " / ")
    }

    func layoutRow(_ title: String?, _ key: WritableKeyPath<OffloadSettings, String>,
                   presets: [String], client: Bool, custom: Binding<Bool>) -> some View {
        let current = model.settings[keyPath: key]
        let selection = Binding<String>(
            get: { custom.wrappedValue ? "custom" : current },
            set: { value in
                if value == "custom" {
                    custom.wrappedValue = true
                } else {
                    custom.wrappedValue = false
                    model.settings[keyPath: key] = value
                }
            })
        let text = Binding<String>(
            get: { model.settings[keyPath: key] },
            set: { model.settings[keyPath: key] = $0 })
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                if let title { Text(title).font(.caption).frame(width: 56, alignment: .leading) }
                Picker("", selection: selection) {
                    ForEach(presets, id: \.self) { t in
                        Text(FolderLayout.example(t, dateFormat: model.settings.dateFormat, client: client)).tag(t)
                    }
                    Divider()
                    Text("Custom…").tag("custom")
                }
                .labelsHidden()
            }
            if custom.wrappedValue {
                TextField("{client}/{date}_{shoot}", text: text)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                Text("Tags: \(FolderLayout.tagHelp) · use / for a subfolder")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Text("e.g. \(fullExample(current, client: client))")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
    }

    func folderRow(_ title: String, _ hint: String, _ key: WritableKeyPath<OffloadSettings, String>, optional: Bool) -> some View {
        let path = model.settings[keyPath: key]
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                if optional && !path.isEmpty {
                    Button("Clear") { model.settings[keyPath: key] = "" }.controlSize(.small)
                }
                Button("Choose…") { choose(title, key) }.controlSize(.small)
            }
            Text(path.isEmpty ? hint : path)
                .font(.caption2)
                .foregroundStyle(path.isEmpty && !optional ? Color.orange : Color.secondary)
                .lineLimit(2).truncationMode(.head)
        }
    }

    /// Readable label for a date format, e.g. yy_MM_dd -> YY_MM_DD_ShootName
    func pattern(_ format: String) -> String {
        format.replacingOccurrences(of: "yyyy", with: "YYYY")
            .replacingOccurrences(of: "yy", with: "YY")
            .replacingOccurrences(of: "MM", with: "MM")
            .replacingOccurrences(of: "dd", with: "DD") + "_ShootName"
    }

    func example(_ format: String) -> String {
        let f = DateFormatter()
        f.dateFormat = format
        return f.string(from: Date())
    }

    func choose(_ title: String, _ key: WritableKeyPath<OffloadSettings, String>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use this folder"
        panel.message = "Pick the \(title.lowercased()). Each shoot gets its own dated folder inside it."
        let current = model.settings[keyPath: key]
        if !current.isEmpty { panel.directoryURL = URL(fileURLWithPath: current) }
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            model.settings[keyPath: key] = url.path
        }
    }
}
