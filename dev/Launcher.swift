import AppKit
import CoreGraphics
import Darwin
import GameController
import SwiftUI
import UniformTypeIdentifiers

private struct Resolution: Hashable, Comparable {
    var width: Int
    var height: Int
    var key: String { "\(width)x\(height)" }
    var title: String { "\(width) × \(height)" }
    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.height == rhs.height ? lhs.width < rhs.width : lhs.height < rhs.height
    }
    init(_ w: Int, _ h: Int) { width = w; height = h }
    init?(_ key: String) {
        let fields = key.split(separator: "x")
        guard fields.count == 2, let w = Int(fields[0]), let h = Int(fields[1]),
              (320...8192).contains(w), (240...8192).contains(h) else { return nil }
        self.init(w, h)
    }
}

private struct PadButton: Identifiable {
    let id: String
    let index: Int
    let xbox: String
    let ps: String
    let switchPro: String
    func title(_ profile: String) -> String {
        switch profile {
        case "ps": return NSLocalizedString(ps, comment: "")
        case "switch": return switchPro
        default: return xbox
        }
    }
}
private let buttons: [PadButton] = [
    .init(id: "a", index: 0, xbox: "A", ps: "× Kreuz", switchPro: "B"),
    .init(id: "b", index: 1, xbox: "B", ps: "○ Kreis", switchPro: "A"),
    .init(id: "x", index: 2, xbox: "X", ps: "□ Quadrat", switchPro: "Y"),
    .init(id: "y", index: 3, xbox: "Y", ps: "△ Dreieck", switchPro: "X"),
    .init(id: "lb", index: 9, xbox: "LB", ps: "L1", switchPro: "L"),
    .init(id: "rb", index: 10, xbox: "RB", ps: "R1", switchPro: "R"),
    .init(id: "start", index: 6, xbox: "Menu", ps: "Options", switchPro: "+"),
    .init(id: "back", index: 4, xbox: "View", ps: "Share / Create", switchPro: "−"),
    .init(id: "l3", index: 7, xbox: "LS", ps: "L3", switchPro: "L-Stick"),
    .init(id: "r3", index: 8, xbox: "RS", ps: "R3", switchPro: "R-Stick"),
    .init(id: "up", index: 11, xbox: "↑", ps: "↑", switchPro: "↑"),
    .init(id: "down", index: 12, xbox: "↓", ps: "↓", switchPro: "↓"),
    .init(id: "left", index: 13, xbox: "←", ps: "←", switchPro: "←"),
    .init(id: "right", index: 14, xbox: "→", ps: "→", switchPro: "→")
]
private func standardMapping(_ profile: String) -> [String: Int] {
    var mapping = Dictionary(uniqueKeysWithValues: buttons.map { ($0.id, $0.index) })
    if profile == "switch" { mapping["a"] = 1; mapping["b"] = 0; mapping["x"] = 3; mapping["y"] = 2 }
    return mapping
}

private struct DisplayChoice: Identifiable {
    let id: String
    let number: CGDirectDisplayID
    let name: String
    let refresh: Int
}
private struct Settings {
    var display = "auto"
    var fullscreen = false
    var resolution = Resolution(1920, 1080)
    var window = Resolution(1280, 720)
    var aspect = "16:9"
    var framerate = "60"
    var aa = "msaa4"
    var quality = "quality"
    var anisotropy = 16
    var fog = true
    var reflections = true
    var language = 2
    var raceHUD = true
    var hudShortcut = true
    var skipLogos = true
    var profile = "xbox"
    var icons = "auto"
    var deadzone = 10.0
    var sensitivity = 5.0
    var sensitivityOverride = false
    var rumble = 100.0
    var vibration = true
    var swapTriggers = false
    var invertSteering = false
    var showLauncher = true
    var metalHUD = false
    var mapping = standardMapping("xbox")
}

private struct IniFile {
    let url: URL
    var content: String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
    func values() -> [String: String] {
        var result: [String: String] = [:]
        for line in content.components(separatedBy: .newlines) {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 && !parts[0].hasPrefix("#") && !parts[0].hasPrefix(";") { result[parts[0]] = parts[1] }
        }
        return result
    }
    func update(_ values: [String: String], separator: String = "=") throws {
        var remaining = Set(values.keys)
        var lines: [String] = []
        for line in content.components(separatedBy: .newlines) {
            let key = line.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
            if let value = values[key] {
                if remaining.remove(key) != nil { lines.append(key + separator + value) }
            } else { lines.append(line) }
        }
        while lines.last == "" { lines.removeLast() }
        lines += remaining.sorted().map { $0 + separator + values[$0]! }
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

@MainActor private final class Model: ObservableObject {
    @Published var settings = Settings() { didSet { saved = false } }
    @Published var modes: [Resolution] = []
    @Published var displays: [DisplayChoice] = []
    @Published var displayName = "Bildschirm"
    @Published var refresh = 60
    @Published var controllers = NSLocalizedString("Kein Controller verbunden", comment: "")
    @Published var error: String?
    @Published var saved = false
    private var screenAspect = 16.0 / 9.0
    private let options: IniFile
    private let original: IniFile
    @Published var retail: URL
    @Published var selectedGameSource: URL?
    @Published var compatibleFile: URL?
    @Published var importing = false
    @Published var importStatus = ""
    @Published var readyToPlay = false
    let support: URL
    private var profiles: [String: [String: Int]] = [:]
    private var observers: [NSObjectProtocol] = []

    init() {
        let saveRoot = GameImport.saves, gameRoot = GameImport.selectedRoot()
        support = saveRoot; retail = gameRoot
        options = IniFile(url: saveRoot.appendingPathComponent("options.ini"))
        original = IniFile(url: saveRoot.appendingPathComponent("outrun2006.ini"))
        readyToPlay = GameImport.ready(gameRoot)
        load()
        updateDisplays(); updateControllers()
        for name in [NSWindow.didChangeScreenNotification, NSApplication.didChangeScreenParametersNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                if let window = notification.object as? NSWindow, window.title != "OutRun 2006 – Launcher" { return }
                Task { @MainActor in self?.updateDisplays() }
            })
        }
        for name in [NSNotification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.updateControllers() }
            })
        }
    }

    func load() {
        let v = options.values()
        let legacy = FileManager.default.fileExists(atPath: original.url.path) ? original.values() : IniFile(url: retail.appendingPathComponent("outrun2006.ini")).values()
        var s = Settings()
        s.display = v["mac_display_uuid"] ?? "auto"
        s.fullscreen = v["display"] == "fullscreen"
        s.resolution = v["resolution"].flatMap(Resolution.init) ?? s.resolution
        s.window = Resolution(Int(v["mac_window_width"] ?? "") ?? s.window.width, Int(v["mac_window_height"] ?? "") ?? s.window.height)
        s.aspect = v["aspect"] ?? (v["widescreen"] == "0" ? "4:3" : "16:9")
        if !["screen", "4:3", "16:10", "16:9", "21:9", "32:9"].contains(s.aspect) { s.aspect = "16:9" }
        s.framerate = v["framerate"] ?? "60"
        s.aa = v["antialiasing"] ?? s.aa
        if !["off", "fxaa", "msaa2", "msaa4", "metalfx"].contains(s.aa) { s.aa = "msaa4" }
        s.quality = v["fsr_quality"] ?? s.quality
        if !["quality", "balanced", "performance", "ultra-performance"].contains(s.quality) { s.quality = "quality" }
        s.anisotropy = Int(v["anisotropic_filtering"] ?? "") ?? 16
        s.fog = legacy["DX/FOG"] != "0"
        s.reflections = v["reflections"] != "0"
        s.language = min(4, max(0, Int(legacy["LANGUAGE"] ?? "") ?? 2))
        s.raceHUD = v["mac_race_hud"] != "0"
        s.hudShortcut = v["hud_toggle"] != "0"; s.skipLogos = v["skip_logos"] != "0"
        s.profile = v["mac_pad_profile"] ?? "xbox"
        if !["xbox", "ps", "switch"].contains(s.profile) { s.profile = "xbox" }
        s.icons = v["button_icons"] ?? "auto"
        if !["auto", "xbox", "ps", "switch", "off"].contains(s.icons) { s.icons = "auto" }
        s.deadzone = min(90, max(0, (Double(v["steering_dead_zone"] ?? "") ?? (v["steering_dead_zone"] == "off" ? 0.2 : 0.1)) * 100))
        s.sensitivityOverride = Double(v["steering_sensitivity"] ?? "") != nil
        s.sensitivity = min(10, max(0, Double(v["steering_sensitivity"] ?? "") ?? 5))
        s.rumble = min(100, max(0, Double(v["vibration_strength"] ?? "") ?? 100))
        s.vibration = v["vibration"] != "0"
        s.swapTriggers = v["mac_pad_swap_triggers"] == "1"; s.invertSteering = v["mac_pad_invert_steering"] == "1"
        s.showLauncher = v["mac_launcher_show"] != "0"; s.metalHUD = v["mac_launcher_metal_hud"] == "1"
        s.mapping = standardMapping(s.profile)
        let valid = Set(buttons.map(\.index))
        for button in buttons {
            if let source = Int(v["mac_pad_map_" + button.id] ?? ""), valid.contains(source) { s.mapping[button.id] = source }
        }
        if let data = try? Data(contentsOf: support.appendingPathComponent("ControllerProfiles.plist")),
           let stored = try? PropertyListDecoder().decode([String: [String: Int]].self, from: data) { profiles = stored }
        profiles[s.profile] = s.mapping
        settings = s
    }

    func chooseGameSource(files: Bool = false) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = !files; panel.canChooseFiles = files
        if files { panel.allowedContentTypes = ["iso", "exe"].compactMap { UTType(filenameExtension: $0) } }
        panel.allowsMultipleSelection = false; panel.prompt = NSLocalizedString("Spieldaten auswählen", comment: "")
        panel.message = NSLocalizedString(files ? "Wähle eine Windows-Setup-EXE oder das ISO-Abbild deiner PC-DVD." : "Wähle den Ordner deiner eigenen OutRun 2006-PC-Installation.", comment: "")
        if panel.runModal() == .OK { selectedGameSource = panel.url; importStatus = "" }
    }
    func chooseCompatibleFile() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.canChooseFiles = true
        panel.allowsMultipleSelection = false; panel.prompt = NSLocalizedString("Datei auswählen", comment: "")
        panel.message = NSLocalizedString("Wähle eine kompatible OR2006C2C.EXE oder deinen vorbereiteten OR2006C2C.cache.", comment: "")
        if panel.runModal() == .OK { compatibleFile = panel.url }
    }
    func importGame() {
        guard let source = selectedGameSource, !importing else { return }
        let compatible = compatibleFile
        importing = true; importStatus = NSLocalizedString("Spieldaten werden geprüft …", comment: "")
        Task { @MainActor [self] in
            do {
                try await Task.detached(priority: .userInitiated) { [weak self] in
                    try GameImport.prepare(game: source, compatible: compatible) { status in
                        Task { @MainActor in self?.importStatus = status }
                    }
                }.value
                retail = GameImport.imported; readyToPlay = true; importStatus = NSLocalizedString("Import erfolgreich. OutRun ist spielbereit.", comment: "")
                if !FileManager.default.fileExists(atPath: original.url.path) { settings.language = min(4, max(0, Int(IniFile(url: retail.appendingPathComponent("outrun2006.ini")).values()["LANGUAGE"] ?? "2") ?? 2)) }
            } catch { self.error = error.localizedDescription; importStatus = NSLocalizedString("Import fehlgeschlagen.", comment: "") }
            importing = false
        }
    }

    func updateDisplays() {
        displays = NSScreen.screens.enumerated().compactMap { index, screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? String(number.uint32Value)
            let name = screen.localizedName + " (\(index + 1))"
            return DisplayChoice(id: id, number: number.uint32Value, name: name, refresh: screen.maximumFramesPerSecond)
        }
        if settings.display != "auto" && !displays.contains(where: { $0.id == settings.display }) { settings.display = "auto" }
        let choice = displays.first(where: { $0.id == settings.display }) ?? displays.first(where: { $0.number == CGMainDisplayID() }) ?? displays.first
        let id = choice?.number ?? CGMainDisplayID()
        displayName = choice?.name ?? "Bildschirm"; refresh = choice?.refresh ?? 60
        let list = CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary) as? [CGDisplayMode] ?? []
        var result = Set<Resolution>()
        func add(_ mode: CGDisplayMode) {
            for choice in [Resolution(mode.width, mode.height), Resolution(mode.pixelWidth, mode.pixelHeight)] {
                if (320...8192).contains(choice.width) && (240...8192).contains(choice.height) { result.insert(choice) }
            }
        }
        for mode in list { add(mode) }
        if let current = CGDisplayCopyDisplayMode(id) {
            add(current); screenAspect = Double(current.width) / Double(max(1, current.height))
        }
        modes = result.sorted()
    }

    var resolutions: [Resolution] {
        var result = Set(modes)
        let ratio: Double
        switch settings.aspect {
        case "4:3": ratio = 4.0 / 3.0
        case "16:10": ratio = 16.0 / 10.0
        case "21:9": ratio = min(64.0 / 27.0, max(16.0 / 9.0, screenAspect))
        case "32:9": ratio = min(32.0 / 9.0, max(16.0 / 9.0, screenAspect))
        default: ratio = 16.0 / 9.0
        }
        for h in [480, 720, 900, 1080, 1440, 1800, 2160] {
            result.insert(Resolution(Int((Double(h) * ratio / 2).rounded()) * 2, h))
        }
        result.insert(settings.resolution)
        return result.sorted()
    }
    var rates: [String] {
        var values = ["60"] + [120, 144, 165, 180, 200, 240, 280, 300, 360, 480, 500, 540, 600, 720, 1000].filter { $0 < refresh }.map(String.init)
        if refresh > 60 { values.append(String(refresh)) }
        if !values.contains(settings.framerate) && settings.framerate != "screen" { values.append(settings.framerate) }
        return values + ["screen"]
    }
    func updateControllers() {
        let names = GCController.controllers().map { $0.vendorName ?? "Gamepad" }
        controllers = names.isEmpty ? NSLocalizedString("Kein Controller verbunden", comment: "") : names.joined(separator: ", ")
    }
    func selectProfile(_ profile: String) {
        profiles[settings.profile] = settings.mapping
        settings.profile = profile; settings.mapping = profiles[profile] ?? standardMapping(profile); settings.icons = profile
    }
    func map(_ button: PadButton, to physical: Int) {
        let previous = settings.mapping[button.id] ?? button.index
        if let other = buttons.first(where: { $0.id != button.id && (settings.mapping[$0.id] ?? $0.index) == physical }) { settings.mapping[other.id] = previous }
        settings.mapping[button.id] = physical
    }
    func resetController() {
        settings.mapping = standardMapping(settings.profile); settings.deadzone = 10; settings.sensitivity = 5; settings.sensitivityOverride = false
        settings.rumble = 100; settings.vibration = true; settings.swapTriggers = false; settings.invertSteering = false
    }
    func resetGraphics() {
        let defaults = Settings()
        settings.fullscreen = defaults.fullscreen; settings.window = defaults.window; settings.resolution = defaults.resolution
        settings.aspect = defaults.aspect; settings.aa = defaults.aa; settings.framerate = defaults.framerate
        settings.quality = defaults.quality; settings.anisotropy = defaults.anisotropy; settings.fog = defaults.fog; settings.reflections = defaults.reflections
    }
    func save() throws {
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let s = settings
        var values: [String: String] = [
            "display": s.fullscreen ? "fullscreen" : "window", "mac_display_uuid": s.display, "resolution": s.resolution.key,
            "mac_window_width": String(s.window.width), "mac_window_height": String(s.window.height),
            "aspect": s.aspect, "widescreen": s.aspect == "4:3" ? "0" : "1", "framerate": s.framerate,
            "antialiasing": s.aa, "fsr_quality": s.quality, "anisotropic_filtering": String(s.anisotropy),
            "reflections": s.reflections ? "1" : "0", "mac_race_hud": s.raceHUD ? "1" : "0", "skip_logos": s.skipLogos ? "1" : "0", "hud_toggle": s.hudShortcut ? "1" : "0",
            "mac_pad_profile": s.profile, "button_icons": s.icons, "steering_dead_zone": String(format: "%.2f", s.deadzone / 100),
            "steering_sensitivity": s.sensitivityOverride ? String(Int(s.sensitivity)) : "off", "vibration": s.vibration ? "1" : "0", "vibration_strength": String(Int(s.rumble)),
            "mac_pad_swap_triggers": s.swapTriggers ? "1" : "0", "mac_pad_invert_steering": s.invertSteering ? "1" : "0",
            "mac_launcher_show": s.showLauncher ? "1" : "0", "mac_launcher_metal_hud": s.metalHUD ? "1" : "0"
        ]
        for button in buttons { values["mac_pad_map_" + button.id] = String(s.mapping[button.id] ?? button.index) }
        if !FileManager.default.fileExists(atPath: original.url.path), FileManager.default.fileExists(atPath: retail.appendingPathComponent("outrun2006.ini").path) {
            try FileManager.default.copyItem(at: retail.appendingPathComponent("outrun2006.ini"), to: original.url)
        }
        try original.update(["DX/RES/WIDTH": String(s.resolution.width), "DX/RES/HEIGHT": String(s.resolution.height),
                             "DX/WINDOWED": s.fullscreen ? "0" : "1", "DX/FOG": s.fog ? "1" : "0",
                             "DX/ANTIALIASING": s.aa == "msaa4" ? "2" : s.aa == "msaa2" ? "1" : "0", "LANGUAGE": String(s.language)], separator: " = ")
        try options.update(values)
        profiles[s.profile] = s.mapping
        try PropertyListEncoder().encode(profiles).write(to: support.appendingPathComponent("ControllerProfiles.plist"), options: .atomic)
        saved = true
    }
    func play() {
        guard readyToPlay else { error = NSLocalizedString("Importiere zuerst die Spieldaten im Tab Spieldaten.", comment: ""); return }
        do {
            try save()
            if ProcessInfo.processInfo.environment["MTL_HUD_ENABLED"] == nil { setenv("MTL_HUD_ENABLED", settings.metalHUD ? "1" : "0", 1) }
            let game = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/OutRunMacGame").path
            var args = [game, "--data=\(retail.path)"] + (GameImport.portableRoot.map { ["--home=\($0.path)"] } ?? [])
            var skipValue = false
            for arg in CommandLine.arguments.dropFirst() {
                if skipValue { skipValue = false; continue }
                if ["--data", "--home", "--game", "--exe"].contains(arg) { skipValue = true; continue }
                if ["--play", "--prepare"].contains(arg) || ["--data=", "--home=", "--game=", "--exe="].contains(where: { arg.hasPrefix($0) }) { continue }
                args.append(arg)
            }
            let argv = args.map { strdup($0) } + [nil]
            execv(game, argv)
            let code = errno
            for pointer in argv { free(pointer) }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        } catch { self.error = error.localizedDescription }
    }
}

private struct LauncherView: View {
    @ObservedObject var model: Model
    @State private var tab: String
    init(model: Model) { self.model = model; _tab = State(initialValue: model.readyToPlay ? "Grafik" : "Spieldaten") }
    let windows = [Resolution(960, 540), Resolution(1280, 720), Resolution(1600, 900), Resolution(1920, 1080), Resolution(2560, 1440)]
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("OutRun 2006 – Coast 2 Coast").font(.title2.bold())
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "OutRunPortVersion") as? String ?? "0.9")").font(.subheadline)
                    Text("App-Bundle-Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.2")").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(); Text("Apple Silicon · Metal").font(.caption).foregroundStyle(.secondary)
            }.padding(20)
            Picker("Einstellungen", selection: $tab) {
                Label("Grafik", systemImage: "display").tag("Grafik")
                Label("Input", systemImage: "gamecontroller").tag("Input")
                Label("Spiel", systemImage: "flag.checkered").tag("Spiel")
                Label("Spieldaten", systemImage: "folder").tag("Spieldaten")
                Label("System", systemImage: "gearshape").tag("System")
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 22).padding(.bottom, 12)
            Divider()
            Group {
                switch tab {
                case "Input": inputView
                case "Spiel": gameView
                case "System": systemView
                case "Spieldaten": filesView
                default: graphicsView
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                Toggle("Launcher beim Start anzeigen", isOn: $model.settings.showLauncher).toggleStyle(.checkbox)
                Spacer()
                if model.saved { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Einstellungen gespeichert") }
                Button("Beenden") { NSApp.terminate(nil) }.disabled(model.importing)
                Button("Speichern") { do { try model.save() } catch { model.error = error.localizedDescription } }.disabled(model.importing)
                Button("Spielen", systemImage: "play.fill") { model.play() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.readyToPlay || model.importing)
            }.padding(20)
        }.frame(width: 690, height: 740)
        .alert("OutRun 2006", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
    var graphicsView: some View {
        Form {
            Section("Anzeige") {
                Picker("Bildschirm", selection: Binding(get: { model.settings.display }, set: { model.settings.display = $0; model.updateDisplays() })) {
                    Text("Hauptbildschirm (automatisch)").tag("auto")
                    ForEach(model.displays) { display in Text("\(display.name) · \(display.refresh) Hz").tag(display.id) }
                }
                Picker("Anzeigemodus", selection: $model.settings.fullscreen) { Text("Fenster").tag(false); Text("Vollbild").tag(true) }.pickerStyle(.segmented)
                Picker("Auflösung", selection: $model.settings.resolution) {
                    ForEach(model.resolutions, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Fenstergröße (Punkte)", selection: $model.settings.window) {
                    ForEach(Array(Set(windows + [model.settings.window])).sorted(), id: \.self) { Text($0.title).tag($0) }
                }.disabled(model.settings.fullscreen)
                Picker("Seitenverhältnis", selection: $model.settings.aspect) {
                    Text("Bildschirm").tag("screen"); Text("4:3 Original").tag("4:3"); Text("16:10").tag("16:10"); Text("16:9").tag("16:9"); Text("21:9").tag("21:9"); Text("32:9").tag("32:9")
                }
                Picker("Bildrate", selection: $model.settings.framerate) {
                    ForEach(model.rates, id: \.self) { Text($0 == "screen" ? NSLocalizedString("Bildschirm", comment: "") : "\($0) FPS").tag($0) }
                }
                Text("Auflösung und Seitenverhältnis lassen sich auch direkt im Spiel unter Anzeige ändern.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Bildqualität") {
                Picker("Kantenglättung / Upscaling", selection: $model.settings.aa) {
                    Text("Aus").tag("off"); Text("FXAA").tag("fxaa"); Text("MSAA 2×").tag("msaa2"); Text("MSAA 4×").tag("msaa4"); Text("MetalFX").tag("metalfx")
                }
                if model.settings.aa == "metalfx" { Picker("MetalFX-Qualität", selection: $model.settings.quality) {
                    Text("Qualität").tag("quality"); Text("Ausgewogen").tag("balanced"); Text("Leistung").tag("performance"); Text("Maximale Leistung").tag("ultra-performance")
                } }
                Picker("Anisotrope Filterung", selection: $model.settings.anisotropy) {
                    ForEach(Array(Set([0,2,4,8,16,model.settings.anisotropy])).sorted(), id: \.self) { Text($0 == 0 ? NSLocalizedString("Aus / Standard", comment: "") : "\($0)×").tag($0) }
                }
                Toggle("Nebel (Fog)", isOn: $model.settings.fog)
                Toggle("Fahrzeugreflexionen", isOn: $model.settings.reflections)
            }
        }.formStyle(.grouped)
    }
    var inputView: some View {
        Form {
            Section("Controller") {
                LabeledContent("Verbindung", value: model.controllers)
                Picker("Controller-Profil", selection: Binding(get: { model.settings.profile }, set: { model.selectProfile($0) })) {
                    Text("Xbox").tag("xbox"); Text("PlayStation / DualSense").tag("ps"); Text("Nintendo Switch Pro").tag("switch")
                }
                Picker("Tastensymbole im Spiel", selection: $model.settings.icons) {
                    Text("Automatisch").tag("auto"); Text("Xbox").tag("xbox"); Text("PlayStation").tag("ps"); Text("Switch").tag("switch"); Text("Original").tag("off")
                }
                slider("Lenk-Totzone", value: $model.settings.deadzone, range: 0...90, unit: "%")
                Toggle("Lenkempfindlichkeit überschreiben", isOn: $model.settings.sensitivityOverride)
                slider("Lenkempfindlichkeit", value: $model.settings.sensitivity, range: 0...10, unit: " / 10").disabled(!model.settings.sensitivityOverride)
                Toggle("Vibration", isOn: $model.settings.vibration)
                slider("Vibrationsstärke", value: $model.settings.rumble, range: 0...100, unit: "%").disabled(!model.settings.vibration)
                Toggle("Gas und Bremse (Trigger) tauschen", isOn: $model.settings.swapTriggers)
                Toggle("Lenkrichtung invertieren", isOn: $model.settings.invertSteering)
            }
            Section {
                ForEach(buttons) { button in
                    Picker(button.xbox, selection: Binding(get: { model.settings.mapping[button.id] ?? button.index }, set: { model.map(button, to: $0) })) {
                        ForEach(buttons) { physical in Text(physical.title(model.settings.profile)).tag(physical.index) }
                    }
                }
                Button("Profil zurücksetzen") { model.resetController() }
            } header: { Text("Tastenbelegung") } footer: { Text("Die linke Spalte ist die Standardtaste des Spiels. Rechts wählst du die physische Taste. Fahraktionen und Tastaturbelegung kannst du im Spiel unter Steuerung konfigurieren.") }
        }.formStyle(.grouped)
    }
    var gameView: some View {
        Form {
            Section("Sprache") {
                Picker("Spielsprache", selection: $model.settings.language) {
                    Text("English").tag(0); Text("Français").tag(1); Text("Deutsch").tag(2); Text("Italiano").tag(3); Text("Español").tag(4)
                }
            }
            Section("Spieloptionen") {
                Toggle("Intro-Logos überspringen", isOn: $model.settings.skipLogos)
            }
            Section("Einblendungen") {
                Toggle("Renn-HUD anzeigen", isOn: $model.settings.raceHUD)
                Toggle("HUD-Umschaltung im Rennen (F10 / Steuerkreuz links)", isOn: $model.settings.hudShortcut)
                Toggle("Metal Performance HUD", isOn: $model.settings.metalHUD)
            }
        }.formStyle(.grouped)
    }
    var filesView: some View {
        Form {
            Section("Spielinstallation") {
                LabeledContent("Status") {
                    Label(model.readyToPlay ? "Spielbereit" : "Spieldaten erforderlich", systemImage: model.readyToPlay ? "checkmark.circle.fill" : "folder.badge.questionmark")
                        .foregroundStyle(model.readyToPlay ? .green : .secondary)
                }
                if model.readyToPlay { LabeledContent("Importierter Ordner", value: model.retail.path).lineLimit(2) }
                Button("PC-Spielordner auswählen …", systemImage: "folder") { model.chooseGameSource() }.disabled(model.importing)
                Button("Installations-EXE oder ISO auswählen …", systemImage: "opticaldisc") { model.chooseGameSource(files: true) }.disabled(model.importing)
                if let folder = model.selectedGameSource { Text(folder.path).font(.caption).foregroundStyle(.secondary) }
                Button("Kompatible EXE oder Cache auswählen …", systemImage: "doc.badge.plus") { model.chooseCompatibleFile() }.disabled(model.importing)
                if let file = model.compatibleFile { LabeledContent("Zusatzdatei", value: file.lastPathComponent); Button("Zusatzdatei entfernen") { model.compatibleFile = nil } }
                Text("Falls die EXE deiner eigenen Installation nicht von der nativen Engine unterstützt wird, wähle eine kompatible OR2006C2C.EXE oder einen bereits lokal vorbereiteten OR2006C2C.cache. Der Import prüft die erforderlichen Datenbereiche.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Spieldaten importieren", systemImage: "square.and.arrow.down") { model.importGame() }.buttonStyle(.borderedProminent).disabled(model.selectedGameSource == nil || model.importing)
                if model.importing { ProgressView().controlSize(.small) }
                if !model.importStatus.isEmpty { Text(model.importStatus).foregroundStyle(.secondary) }
            }
            Section("Eigene Spielkopie") {
                Text("Du benötigst die PC-Version von OutRun 2006: Coast 2 Coast. Der Import kopiert deine Spielressourcen und den lokal geprüften Datencache in Application Support oder den von Quiver gewählten Datenordner. Die Originalinstallation wird nicht geändert.")
                Button("Importierten Ordner öffnen", systemImage: "folder") { NSWorkspace.shared.open(model.retail) }.disabled(!model.readyToPlay)
            }
        }.formStyle(.grouped)
    }
    var systemView: some View {
        Form {
            Section("Spieldaten") {
                Button("Spielstände und Einstellungen öffnen", systemImage: "folder") {
                    try? FileManager.default.createDirectory(at: model.support, withIntermediateDirectories: true); NSWorkspace.shared.open(model.support)
                }
                Button("Grafik-Standardeinstellungen wiederherstellen") { model.resetGraphics() }
                Text("Halte die Wahltaste (⌥) beim Start gedrückt, wenn der Launcher ausgeblendet ist.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
    func slider(_ label: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        LabeledContent(label) {
            Slider(value: value, in: range, step: 1).frame(maxWidth: 200)
            Text("\(Int(value.wrappedValue))\(unit)").monospacedDigit().frame(width: 65, alignment: .trailing)
        }
    }
}
@MainActor private final class Delegate: NSObject, NSApplicationDelegate {
    let model = Model()
    var window: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu(), appItem = NSMenuItem(), submenu = NSMenu()
        submenu.addItem(withTitle: "OutRun beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = submenu; menu.addItem(appItem); NSApp.mainMenu = menu
        if CommandLine.arguments.contains("--play") || (!model.settings.showLauncher && !NSEvent.modifierFlags.contains(.option) && model.readyToPlay) {
            model.play(); if model.error == nil { return }
            if CommandLine.arguments.contains("--play") { fputs("\(model.error ?? "Game data unavailable")\n", stderr); exit(20) }
        }
        let w = NSWindow(contentViewController: NSHostingController(rootView: LauncherView(model: model)))
        w.title = "OutRun 2006 – Launcher"; w.styleMask = [.titled, .closable, .miniaturizable]; w.center(); w.makeKeyAndOrderFront(nil)
        window = w; NSApp.activate(ignoringOtherApps: true); model.updateDisplays()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
@main struct Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--prepare") { exit(GameImport.commandLinePrepare()) }
        let app = NSApplication.shared; let delegate = Delegate(); app.delegate = delegate; app.setActivationPolicy(.regular); app.run()
    }
}
