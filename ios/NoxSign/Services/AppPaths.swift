import Foundation

enum AppPaths {
    private static let fm = FileManager.default

    static var documents: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var root: URL {
        documents.appendingPathComponent("NoxSign", isDirectory: true)
    }

    static var importedDir: URL {
        root.appendingPathComponent("Imported", isDirectory: true)
    }

    static var signedDir: URL {
        root.appendingPathComponent("Signed", isDirectory: true)
    }

    static var appSupport: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NoxSign", isDirectory: true)
    }

    static var iconsDir: URL {
        appSupport.appendingPathComponent("Icons", isDirectory: true)
    }

    static var groupsDir: URL {
        appSupport.appendingPathComponent("Groups", isDirectory: true)
    }

    static var workDir: URL {
        fm.temporaryDirectory.appendingPathComponent("NoxSign-Work", isDirectory: true)
    }

    static var libraryFile: URL {
        appSupport.appendingPathComponent("library.json")
    }

    static var sourcesFile: URL {
        appSupport.appendingPathComponent("sources.json")
    }

    static var devicesFile: URL {
        appSupport.appendingPathComponent("devices.json")
    }

    static func ensure() {
        for url in [root, importedDir, signedDir, appSupport, iconsDir, groupsDir, workDir] {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    static func url(for item: IPAItem) -> URL {
        let folder = item.kind == .signed ? signedDir : importedDir
        return folder.appendingPathComponent(item.storedName)
    }

    static func iconURL(_ name: String?) -> URL? {
        guard let name, !name.isEmpty else { return nil }
        let url = iconsDir.appendingPathComponent(name)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    static func groupDirectory(_ id: UUID) -> URL {
        groupsDir.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    static func safeName(_ name: String, fallback: String = "app") -> String {
        var value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { value = fallback }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
        value = String(value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.replacingOccurrences(of: "  ", with: " ")
        if value.isEmpty || value == "." || value == ".." { value = fallback }
        if value.count > 100 {
            let ext = (value as NSString).pathExtension
            let stem = (value as NSString).deletingPathExtension
            let cut = String(stem.prefix(90))
            value = ext.isEmpty ? cut : "\(cut).\(ext)"
        }
        return value
    }

    static func sanitizedIPA(_ name: String, fallback: String = "app.ipa") -> String {
        var base = safeName(name, fallback: fallback)
        if (base as NSString).pathExtension.isEmpty {
            base += ".ipa"
        }
        return base
    }

    static func uniqueStoredName(for displayName: String) -> String {
        let prefix = UUID().uuidString.prefix(8).lowercased()
        return "\(prefix)-\(sanitizedIPA(displayName))"
    }

    static func stagePicked(_ url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let folder = fm.temporaryDirectory.appendingPathComponent("noxsign-pick-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent(safeName(url.lastPathComponent, fallback: "file"))
        try fm.copyItem(at: url, to: dest)
        return dest
    }

    static func removeStaged(_ url: URL?) {
        guard let url else { return }
        let folder = url.deletingLastPathComponent()
        guard folder.lastPathComponent.hasPrefix("noxsign-pick-") else { return }
        try? fm.removeItem(at: folder)
    }

    static func cleanupTemporaryFiles() {
        try? fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        if let entries = try? fm.contentsOfDirectory(at: workDir, includingPropertiesForKeys: nil) {
            for entry in entries {
                try? fm.removeItem(at: entry)
            }
        }
        if let tmp = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil) {
            for entry in tmp where entry.lastPathComponent.hasPrefix("noxsign-pick-") || entry.lastPathComponent.hasPrefix("noxsign-dl-") || entry.lastPathComponent.hasPrefix("noxsign-import-") {
                try? fm.removeItem(at: entry)
            }
        }
    }

    static func storageUsed() -> Int64 {
        let folders = [importedDir, signedDir, iconsDir]
        var total: Int64 = 0
        for folder in folders {
            guard let en = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
            for case let url as URL in en {
                if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }
}
