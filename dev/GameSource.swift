import Foundation

/// Resolves a PC installation, a Windows setup executable or a DVD image into
/// the same retail directory consumed by the native game's existing importer.
enum GameSource {
    private static let fm = FileManager.default
    private static let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")

    static func withRoot(_ input: URL, temporary: URL, report: (String) -> Void, use: (URL) throws -> Void) throws {
        let source = input.standardizedFileURL.resolvingSymlinksInPath()
        guard fm.fileExists(atPath: source.path) else { throw GameImport.Failure.wrongData("The selected installation source does not exist.") }
        if source.pathExtension.lowercased() == "iso" && !isDirectory(source) {
            report("Opening DVD image read-only…")
            try withMountedImage(source) { mount in
                try resolve(mount, explicitInstaller: nil, temporary: temporary, report: report, use: use)
            }
        } else if isDirectory(source) {
            try resolve(source, explicitInstaller: nil, temporary: temporary, report: report, use: use)
        } else if source.pathExtension.lowercased() == "exe" {
            try resolve(source.deletingLastPathComponent(), explicitInstaller: source, temporary: temporary, report: report, use: use)
        } else {
            throw GameImport.Failure.wrongData("Choose an installed PC game folder, Setup.exe or a PC DVD ISO image.")
        }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private static func directories(in root: URL) -> [URL] {
        var result = [root]
        let assetNames = Set(GameImport.assetFolders.map { $0.lowercased() })
        guard let entries = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return result }
        for case let entry as URL in entries {
            guard let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), values.isSymbolicLink != true, values.isDirectory == true else { continue }
            // Game asset directories can contain thousands of files. Their
            // parent is the candidate root, not any of their descendants.
            if assetNames.contains(entry.lastPathComponent.lowercased()) { entries.skipDescendants(); continue }
            result.append(entry)
            if entry.pathComponents.count - root.pathComponents.count >= 6 { entries.skipDescendants() }
        }
        return result
    }

    private static func gameRoot(in roots: [URL]) -> URL? {
        roots.first { root in GameImport.required.allSatisfy { GameImport.locate($0, in: root) != nil } }
    }

    private static func resolve(_ root: URL, explicitInstaller: URL?, temporary: URL, report: (String) -> Void, use: (URL) throws -> Void) throws {
        // A selected OR2006C2C.EXE within an installed copy also works.
        if let game = gameRoot(in: [root]) { try use(game); return }
        let roots = explicitInstaller == nil ? directories(in: root) : [root]
        if let game = gameRoot(in: roots) { try use(game); return }
        let extracted = temporary.appendingPathComponent("Extracted", isDirectory: true)
        try fm.createDirectory(at: extracted, withIntermediateDirectories: true)
        if let cabinet = roots.lazy.compactMap({ GameImport.locate("data1.cab", in: $0) }).first(where: { GameImport.locate("data1.hdr", in: $0.deletingLastPathComponent()) != nil }) {
            try extractInstallShield(cabinet, into: extracted, report: report)
        } else {
            let setup = explicitInstaller ?? roots.lazy.compactMap { folder -> URL? in
                let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
                return files.first { file in
                    let name = file.lastPathComponent.lowercased()
                    return name == "setup.exe" || name == "install.exe" || (name.hasSuffix(".exe") && (name.contains("outrun") || name.contains("setup")) && !name.hasPrefix("dx") && !name.hasPrefix("unins"))
                }
            }.first
            guard let setup else { throw GameImport.Failure.wrongData("The DVD contains neither the game files nor a supported installer.") }
            report("Extracting Windows installer files…")
            try extract("innoextract", ["--extract", "--exclude-temp", "--silent", "--output-dir", extracted.path, setup.path])
        }
        try GameImport.checkTree(extracted)
        guard let game = gameRoot(in: directories(in: extracted)) else { throw GameImport.Failure.wrongData("The extracted installer does not contain a complete supported OutRun 2006 PC installation.") }
        try use(game)
    }

    private static func extractInstallShield(_ cabinet: URL, into extracted: URL, report: (String) -> Void) throws {
        // The PC DVD's file groups are installed into similarly named game
        // folders. The cabinet omits those outer directory names.
        for folder in GameImport.assetFolders {
            let group = (folder == "OBJ" ? "Obj" : folder == "mv" ? "MV" : folder) + "Component"
            report("Extracting DVD group \(folder)…")
            try extract("unshield", ["-d", extracted.path, "-g", group, "x", cabinet.path])
            let destination = extracted.appendingPathComponent(folder, isDirectory: true)
            if let directory = GameImport.locate(group, in: extracted), isDirectory(directory) {
                try fm.moveItem(at: directory, to: destination)
            } else if folder == "Motion" {
                // The verified DVD defines MotionComponent with zero files.
                try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            } else {
                throw GameImport.Failure.wrongData("Missing InstallShield file group \(group).")
            }
        }
        // The original executable lives at the DVD root, outside the CABs.
        // The existing cache verifier decides whether it is supported.
        let disc = cabinet.deletingLastPathComponent()
        for name in ["OR2006C2C.EXE", GameImport.cacheName, "outrun2006.ini"] {
            if let file = GameImport.locate(name, in: disc) {
                try fm.copyItem(at: file, to: extracted.appendingPathComponent(name))
            }
        }
        // Some PC DVD images include another edition of the game executable
        // in a subfolder. Offer those local files to the same range verifier.
        // Only the verified cache is retained, never an executable.
        let folders = try fm.contentsOfDirectory(at: disc, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]).sorted { $0.path < $1.path }
        for (index, folder) in folders.enumerated() {
            let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true,
                  let file = GameImport.locate("OR2006C2C.EXE", in: folder) else { continue }
            let properties = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard properties.isRegularFile == true, properties.isSymbolicLink != true,
                  let size = properties.fileSize, size > 0, size <= 64 * 1024 * 1024 else { continue }
            try fm.copyItem(at: file, to: extracted.appendingPathComponent("OR2006C2C-DVD-\(index).exe"))
        }
    }

    private static func extract(_ helper: String, _ arguments: [String]) throws {
        let tool = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/\(helper)")
        guard fm.isExecutableFile(atPath: tool.path) else { throw GameImport.Failure.io("The bundled \(helper) utility is missing.") }
        let process = Process(); process.executableURL = tool; process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe(); process.standardError = errors
        try process.run()
        let log = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw GameImport.Failure.wrongData("The installer could not be extracted with \(helper). \(log.split(separator: "\n").suffix(4).joined(separator: " "))")
        }
    }

    private static func diskCommand(_ arguments: [String]) throws -> [String: Any] {
        let process = Process(); process.executableURL = hdiutil; process.arguments = arguments
        let output = Pipe(); process.standardOutput = output; process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw GameImport.Failure.wrongData("macOS could not open the DVD image.") }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] ?? [:]
    }

    private static func withMountedImage(_ image: URL, use: (URL) throws -> Void) throws {
        let info = try diskCommand(["info", "-plist"])
        let existing = (info["images"] as? [[String: Any]] ?? []).first { entry in
            guard let path = entry["image-path"] as? String else { return false }
            return URL(fileURLWithPath: path).resolvingSymlinksInPath().path == image.path
        }
        let attachment = try existing ?? diskCommand(["attach", "-readonly", "-nobrowse", "-plist", image.path])
        let entities = attachment["system-entities"] as? [[String: Any]] ?? []
        defer {
            // Respect images the player mounted independently.
            if existing == nil, let device = entities.first?["dev-entry"] as? String {
                _ = try? diskCommand(["detach", device])
            }
        }
        guard let mount = entities.compactMap({ $0["mount-point"] as? String }).first else { throw GameImport.Failure.wrongData("The DVD image has no readable filesystem.") }
        try use(URL(fileURLWithPath: mount, isDirectory: true))
    }
}
