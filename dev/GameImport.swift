import CryptoKit
import Foundation
import Darwin

/// The player's installation is read only. The wrapper ships only the native
/// engine, its launcher and the original upstream range-verification utility.
enum GameImport {
    enum Failure: LocalizedError {
        case wrongData(String), executable(String), io(String)
        var errorDescription: String? {
            switch self {
            case .wrongData(let detail): return "The selected source is not a supported OutRun 2006 PC installation. \(detail)"
            case .executable(let detail): return "A compatible original OR2006C2C.EXE or a locally prepared OR2006C2C.cache is required. \(detail)"
            case .io(let detail): return "The game data could not be imported. \(detail)"
            }
        }
        var exitCode: Int32 {
            switch self { case .wrongData: return 20; case .executable: return 21; case .io: return 22 }
        }
    }
    static let cacheName = "OR2006C2C.cache"
    static let assetFolders = ["AS", "Anims", "BK", "Cars", "Chr", "Common", "Driver", "Ghosts", "Media", "Motion", "OBJ", "OCP", "OSO", "RVT", "Scripts", "Sound", "Sprani", "Sprite", "Stage", "Text", "config_text", "mv"]
    // These are the language-independent retail fingerprints also used by
    // rea-outrun-2006 (crates/or-launcher/src/edition.rs); all five matched the
    // owned PC installation used for this port. No data bytes are included.
    static let fingerprints: [(String, String)] = [
        ("Common/obj_course_obj_common_pmt.sz", "0cfc9a4dc659be92f9da7cab3e659638066ca2013125ba90ecc43057c72a6a99"),
        ("Common/def_orhiscores.bin", "426ad7d8d5e706f67435bec9590c7a356a2ef8f58bdc1f38d52af7f8d6d1aa51"),
        ("Driver/obj_driver_rival_pmt.sz", "132618f4bf7bc379aea74472d1c74b40a1e62c8f00115c582dce092743a71e6d"),
        ("Stage/PALM_BT/CS_CS_PALM_BT_bin.sz", "93d84b3f7dd10d07981e16f62a21b2867ef17d4ffca23ad50cb53c5d46df2e38"),
        ("Stage/YOSE_R/CS_CS_YOSE_R_bin.sz", "e0768983cc61734e3431f0b1d75701aef6b5602e8e0b4a04345432a01f0764bc")
    ]
    // Same root sentinels as upstream retail_asset_store_is_game_root.
    static let required = ["Scripts/bin/Races.bin", "Scripts/bin/csc_data_cvt.bin", "Stage/BEAC/coli_CS_BEAC_bin.sz", "Cars/obj_plcar_250gto_pmt.sz", "Sprite/spr_SPRANI_SUMO_FE_CVT_Exst.sz"]
    private static let fm = FileManager.default

    static func argument(_ key: String, in args: [String] = CommandLine.arguments) -> String? {
        for (index, arg) in args.enumerated() {
            if arg.hasPrefix(key + "=") { let v = String(arg.dropFirst(key.count + 1)); return v.isEmpty || v.hasPrefix("{input:") ? nil : v }
            if arg == key && index + 1 < args.count && !args[index + 1].hasPrefix("--") { return args[index + 1] }
        }
        return nil
    }
    static var portableRoot: URL? {
        let value = argument("--home") ?? ProcessInfo.processInfo.environment["RECOMPLAUNCHER_DATA"]
        return value.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
    }
    static var dataRoot: URL {
        portableRoot ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/OutRunMac", isDirectory: true)
    }
    static var saves: URL { dataRoot.appendingPathComponent(portableRoot == nil ? "Saves" : "SaveGame", isDirectory: true) }
    static var imported: URL { dataRoot.appendingPathComponent("GameData", isDirectory: true) }
    static var bundled: URL { Bundle.main.resourceURL!.appendingPathComponent("pc", isDirectory: true) }
    static var setup: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/or2setup") }

    static func locate(_ path: String, in root: URL) -> URL? {
        var url = root
        for component in path.split(separator: "/").map(String.init) {
            let exact = url.appendingPathComponent(component)
            if fm.fileExists(atPath: exact.path) { url = exact; continue }
            guard let entries = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil),
                  let found = entries.first(where: { $0.lastPathComponent.caseInsensitiveCompare(component) == .orderedSame }) else { return nil }
            url = found
        }
        return url
    }
    static func ready(_ root: URL) -> Bool {
        guard let cache = locate(cacheName, in: root), required.allSatisfy({ locate($0, in: root) != nil }) else { return false }
        return (try? runSetup(["--validate-cache", cache.path])) != nil
    }
    static func selectedRoot() -> URL {
        let explicit = argument("--data") ?? ProcessInfo.processInfo.environment["OR2_GAME_ROOT"]
        if let explicit, !explicit.isEmpty { return URL(fileURLWithPath: explicit, isDirectory: true) }
        if ready(imported) { return imported }
        if ready(bundled) { return bundled }
        return imported
    }
    static func digest(_ url: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: url); defer { try? input.close() }
        var sha = SHA256()
        while let block = try input.read(upToCount: 1024 * 1024), !block.isEmpty { sha.update(data: block) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func validateData(_ root: URL) throws {
        for path in required where locate(path, in: root) == nil { throw Failure.wrongData("Missing \(path).") }
        for (path, expected) in fingerprints {
            guard let file = locate(path, in: root) else { throw Failure.wrongData("Missing \(path).") }
            guard try digest(file) == expected else { throw Failure.wrongData("Unrecognised version of \(path). Use an unmodified PC installation.") }
        }
    }
    private static func runSetup(_ arguments: [String]) throws {
        guard fm.isExecutableFile(atPath: setup.path) else { throw Failure.io("The bundled or2setup utility is missing.") }
        let process = Process(); process.executableURL = setup; process.arguments = arguments
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
        if process.terminationStatus != 0 {
            let log = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines).filter { !$0.contains("Checking the game data") }.suffix(5).joined(separator: "\n")
            throw Failure.executable(log)
        }
    }
    static func checkTree(_ root: URL) throws {
        if try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true { throw Failure.wrongData("A game directory is a symbolic link: \(root.lastPathComponent).") }
        var enumerationError: Error?
        guard let entries = fm.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [], errorHandler: { _, error in enumerationError = error; return false }) else {
            throw Failure.wrongData("Cannot enumerate \(root.lastPathComponent).")
        }
        for case let file as URL in entries {
            if try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true { throw Failure.wrongData("Symbolic link in game files: \(file.lastPathComponent).") }
        }
        if let enumerationError { throw enumerationError }
    }
    static func prepare(game root: URL, compatible: URL? = nil, destination: URL = imported, report: (String) -> Void = { _ in }) throws {
        let input = root.standardizedFileURL.resolvingSymlinksInPath()
        let target = destination.standardizedFileURL
        guard input.path != target.path, !target.path.hasPrefix(input.path + "/"), !input.path.hasPrefix(target.path + "/") else {
            throw Failure.wrongData("Choose your original installation outside the imported GameData folder.")
        }
        let parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let lock = open(parent.appendingPathComponent(".outrun-import.lock").path, O_CREAT | O_NOFOLLOW | O_RDWR, S_IRUSR | S_IWUSR)
        guard lock >= 0 else { throw Failure.io("Cannot open the import lock.") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure.io("Another game import is already running.") }
        let temporary = parent.appendingPathComponent(".import-\(UUID().uuidString)")
        let stage = temporary.appendingPathComponent("GameData", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        var cleanup = true
        defer { if cleanup { try? fm.removeItem(at: temporary) } }
        try GameSource.withRoot(input, temporary: temporary, report: report) { source in
            report("Checking original PC game files…")
            try validateData(source)
            report("Validating the executable's required data ranges…")
            if let compatible, compatible.pathExtension.lowercased() == "cache" {
                try runSetup(["--validate-cache", compatible.path]); try fm.copyItem(at: compatible, to: stage.appendingPathComponent(cacheName))
            } else if let compatible {
                guard compatible.pathExtension.lowercased() == "exe" else { throw Failure.executable("Select an .exe or .cache file.") }
                let exeDir = temporary.appendingPathComponent("exe", isDirectory: true)
                try fm.createDirectory(at: exeDir, withIntermediateDirectories: true)
                try fm.copyItem(at: compatible, to: exeDir.appendingPathComponent("OR2006C2C.EXE"))
                try runSetup([exeDir.path, stage.path])
            } else if let retained = locate(cacheName, in: target), (try? runSetup(["--validate-cache", retained.path])) != nil {
                try fm.copyItem(at: retained, to: stage.appendingPathComponent(cacheName))
            } else if let cache = locate(cacheName, in: source) {
                try runSetup(["--validate-cache", cache.path]); try fm.copyItem(at: cache, to: stage.appendingPathComponent(cacheName))
            } else { try runSetup([source.path, stage.path]) }
            for folder in assetFolders {
                guard let from = locate(folder, in: source) else { continue }
                report("Importing \(folder)…")
                try checkTree(from)
                let destination = stage.appendingPathComponent(folder, isDirectory: true)
                if source.path.hasPrefix(temporary.path + "/") { try fm.moveItem(at: from, to: destination) }
                else { try fm.copyItem(at: from, to: destination) }
            }
            if let ini = locate("outrun2006.ini", in: source) { try fm.copyItem(at: ini, to: stage.appendingPathComponent("outrun2006.ini")) }
            try validateData(stage)
            try runSetup(["--validate-cache", stage.appendingPathComponent(cacheName).path])
        }
        // Transactional swap: keep the previous import until the new one has
        // been fully checked. No Windows executable is retained in GameData.
        let backup = temporary.appendingPathComponent("previous", isDirectory: true)
        let existed = fm.fileExists(atPath: target.path)
        if existed && renameatx_np(AT_FDCWD, stage.path, AT_FDCWD, target.path, UInt32(RENAME_SWAP)) == 0 {
            // APFS supports an atomic exchange of the two complete directories.
        } else {
            if existed { try fm.moveItem(at: target, to: backup) }
            do { try fm.moveItem(at: stage, to: target) }
            catch {
                if existed {
                    do { try fm.moveItem(at: backup, to: target) }
                    catch { cleanup = false; throw Failure.io("Previous import retained at \(backup.path).") }
                }
                throw error
            }
        }
        report("Game import complete.")
    }
    static func commandLinePrepare() -> Int32 {
        guard portableRoot != nil else {
            fputs("Usage: OutRunLauncher --prepare --game=<PC installation folder, installer EXE or ISO> --home=<writable data root> [--exe=<compatible EXE or cache>]\n", stderr); return 20
        }
        let source = argument("--game"), compatible = argument("--exe")
        do {
            if let source {
                var completedStages = 0
                try prepare(game: URL(fileURLWithPath: source), compatible: compatible.map { URL(fileURLWithPath: $0) }) { message in
                    completedStages += 1
                    let estimatedStages = assetFolders.count * (["iso", "exe"].contains(URL(fileURLWithPath: source).pathExtension.lowercased()) ? 2 : 1) + 5
                    let progress = min(0.95, Double(completedStages) / Double(estimatedStages))
                    print(String(format: "progress %.2f %@", progress, message)); fflush(stdout)
                }
                print("progress 1 Game import complete")
            } else {
                // Quiver can retain the previously imported copy across releases.
                try validateData(imported)
                try runSetup(["--validate-cache", imported.appendingPathComponent(cacheName).path])
                print("progress 1 Already built")
            }
            return 0
        } catch {
            let description = error.localizedDescription.replacingOccurrences(of: "\n", with: " ")
            if let failure = error as? Failure {
                switch failure {
                case .wrongData: print("wrong-input game \(description)")
                case .executable: print("wrong-input compatible-exe \(description)")
                case .io: break
                }
            }
            fputs("\(description)\n", stderr); return (error as? Failure)?.exitCode ?? 22
        }
    }
}
