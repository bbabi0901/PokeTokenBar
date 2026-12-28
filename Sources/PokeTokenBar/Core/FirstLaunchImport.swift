import Foundation

/// First launch of PokeTokenBarV2: copies the official app's folder and settings. The originals are only read.
enum FirstLaunchImport {
    enum Outcome: Equatable { case imported, alreadyPresent, nothingToImport, failed }

    /// The rename to `folder` comes last and marks the import as done: a launch that fails or is killed
    /// before it leaves no V2 folder, so the next launch imports again.
    /// A setting V2 already has wins over the official one, so importing again from scratch means clearing
    /// the V2 settings along with the V2 folder.
    static func run(officialFolder: URL, folder: URL, officialSettings: [String: Any], settings: UserDefaults,
                    fileManager: FileManager = .default) -> Outcome {
        if fileManager.fileExists(atPath: folder.path) { return .alreadyPresent }
        // A linked official folder is followed: copying the link would make both apps write into one folder.
        let source = officialFolder.resolvingSymlinksInPath()
        guard fileManager.fileExists(atPath: source.path) else { return .nothingToImport }
        let temporary = folder.deletingLastPathComponent()
            .appendingPathComponent(folder.lastPathComponent + ".importing", isDirectory: true)
        do {
            // Left over from a launch that was killed while copying.
            if fileManager.fileExists(atPath: temporary.path) { try fileManager.removeItem(at: temporary) }
            try fileManager.copyItem(at: source, to: temporary)
            for (key, value) in officialSettings where settings.object(forKey: key) == nil {
                settings.set(value, forKey: key)
            }
            try fileManager.moveItem(at: temporary, to: folder)
            return .imported
        } catch {
            try? fileManager.removeItem(at: temporary)
            AppLog.write("first launch import failed: \(error)")
            return .failed
        }
    }

    /// Only the bundled app imports, and never when `PTB_STATE_DIR` points it somewhere else.
    static func isAllowed(isBundledApp: Bool, stateDirOverride: String?) -> Bool {
        isBundledApp && (stateDirOverride ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
