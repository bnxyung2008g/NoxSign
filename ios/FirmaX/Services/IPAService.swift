import Foundation
import ZIPFoundation

struct ExtractedAppInfo: Sendable {
    let fileName: String
    let title: String
    let bundleId: String
    let version: String
    let build: String
    let minOs: String
    let iconData: Data?
    let appDirectoryName: String
    let executableName: String
}

struct PatchedAppInfo: Sendable {
    let bundleId: String
    let version: String
    let build: String
    let minOs: String
    let executableName: String
}

enum IPAService {
    private static let fm = FileManager.default

    static func inspect(url: URL, originalName: String? = nil) throws -> ExtractedAppInfo {
        guard fm.fileExists(atPath: url.path) else {
            throw AppError.message("No se encontró el archivo IPA.")
        }
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw AppError.message("El archivo no es una IPA (ZIP) válida.")
        }
        let entries = Array(archive)
        guard let infoEntry = entries.first(where: { isInfoPlist(path: $0.path) }) else {
            throw AppError.message("La IPA no contiene Payload/<App>.app/Info.plist.")
        }
        let infoData = try readEntry(archive, entry: infoEntry, maxBytes: 4_000_000)
        guard let rawInfo = try? PropertyListSerialization.propertyList(from: infoData, options: [], format: nil),
              let plist = rawInfo as? [String: Any] else {
            throw AppError.message("No se pudo leer el Info.plist de la IPA.")
        }
        let appPrefix = String(infoEntry.path.dropLast("Info.plist".count))
        let appDirectoryName = appPrefix.split(separator: "/").dropLast().last.map(String.init) ?? "App.app"
        let bundleId = (plist["CFBundleIdentifier"] as? String)?.nonEmpty ?? ""
        guard !bundleId.isEmpty else {
            throw AppError.message("La IPA no tiene CFBundleIdentifier.")
        }
        let title = (plist["CFBundleDisplayName"] as? String)?.nonEmpty
            ?? (plist["CFBundleName"] as? String)?.nonEmpty
            ?? bundleId
        let version = (plist["CFBundleShortVersionString"] as? String)?.nonEmpty ?? ""
        let build = (plist["CFBundleVersion"] as? String)?.nonEmpty ?? ""
        let minOs = (plist["MinimumOSVersion"] as? String)?.nonEmpty ?? ""
        let executable = (plist["CFBundleExecutable"] as? String)?.nonEmpty
            ?? (appDirectoryName.hasSuffix(".app") ? String(appDirectoryName.dropLast(4)) : appDirectoryName)

        var iconData: Data?
        let iconCandidates = entries.filter { entry in
            guard entry.type == .file else { return false }
            let lower = entry.path.lowercased()
            guard entry.path.hasPrefix(appPrefix), lower.hasSuffix(".png") else { return false }
            return lower.contains("appicon") && entry.uncompressedSize > 0
        }
        if let best = iconCandidates.max(by: { $0.uncompressedSize < $1.uncompressedSize }),
           best.uncompressedSize <= 4_000_000 {
            iconData = try? readEntry(archive, entry: best, maxBytes: 4_000_000)
        }

        let display = AppPaths.sanitizedIPA(originalName ?? url.lastPathComponent, fallback: "app.ipa")
        return ExtractedAppInfo(
            fileName: display,
            title: title,
            bundleId: bundleId,
            version: version,
            build: build,
            minOs: minOs,
            iconData: iconData,
            appDirectoryName: appDirectoryName,
            executableName: executable
        )
    }

    static func importIPA(from sourceURL: URL, kind: IPAItem.Kind, signedWith: String?, originalName: String?) throws -> IPAItem {
        let info = try inspect(url: sourceURL, originalName: originalName)
        AppPaths.ensure()
        let id = UUID()
        let storedName = AppPaths.uniqueStoredName(for: info.fileName)
        let folder = kind == .signed ? AppPaths.signedDir : AppPaths.importedDir
        let destination = folder.appendingPathComponent(storedName)
        try? fm.removeItem(at: destination)
        try fm.copyItem(at: sourceURL, to: destination)
        var iconFile: String?
        if let iconData = info.iconData {
            let name = "\(id.uuidString.lowercased()).png"
            let iconURL = AppPaths.iconsDir.appendingPathComponent(name)
            do {
                try iconData.write(to: iconURL, options: .atomic)
                iconFile = name
            } catch {
                iconFile = nil
            }
        }
        let attrs = try? fm.attributesOfItem(atPath: destination.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return IPAItem(
            id: id,
            fileName: info.fileName,
            storedName: storedName,
            kind: kind,
            title: info.title,
            bundleId: info.bundleId,
            version: info.version,
            build: info.build,
            minOs: info.minOs,
            size: size,
            addedDate: Date(),
            iconFile: iconFile,
            signedWith: signedWith
        )
    }

    static func extract(ipaURL: URL, to destination: URL) throws {
        try? fm.removeItem(at: destination)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let archive: Archive
        do {
            archive = try Archive(url: ipaURL, accessMode: .read)
        } catch {
            throw AppError.message("No se pudo abrir la IPA para extraerla.")
        }
        let standardizedDest = destination.standardizedFileURL
        let basePrefix = standardizedDest.path.hasSuffix("/") ? standardizedDest.path : standardizedDest.path + "/"
        for entry in archive {
            let path = entry.path
            if path.isEmpty || path.hasPrefix("/") || path.contains("__MACOSX") { continue }
            let components = path.split(separator: "/").map(String.init)
            if components.contains("..") { continue }
            let target = destination.appendingPathComponent(path).standardizedFileURL
            guard target.path.hasPrefix(basePrefix) else { continue }
            if entry.type == .symlink {
                let linkData = try readEntry(archive, entry: entry, maxBytes: 4096)
                let linkTarget = String(decoding: linkData, as: UTF8.self)
                let resolved = target.deletingLastPathComponent().appendingPathComponent(linkTarget).standardizedFileURL
                guard !linkTarget.isEmpty, !linkTarget.hasPrefix("/"), resolved.path.hasPrefix(basePrefix) else {
                    throw AppError.message("La IPA contiene un enlace simbólico fuera de la carpeta segura.")
                }
            }
            if entry.type == .directory {
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            if fm.fileExists(atPath: target.path) {
                try? fm.removeItem(at: target)
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                _ = try archive.extract(entry, to: target, allowUncontainedSymlinks: false)
            } catch {
                throw AppError.message("No se pudo extraer \(path): \(error.localizedDescription)")
            }
        }
    }

    static func findAppDirectory(in extracted: URL) throws -> URL {
        let payload = extracted.appendingPathComponent("Payload", isDirectory: true)
        guard let children = try? fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            throw AppError.message("La IPA no tiene carpeta Payload.")
        }
        guard let app = children.first(where: { $0.pathExtension.lowercased() == "app" }) else {
            throw AppError.message("No se encontró la app .app dentro de Payload.")
        }
        return app
    }

    static func patchInfoPlist(appDirectory: URL, options: SignOptions) throws -> PatchedAppInfo {
        let infoURL = appDirectory.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let rawInfo = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              var plist = rawInfo as? [String: Any] else {
            throw AppError.message("No se pudo leer el Info.plist de la app extraída.")
        }
        let executable = (plist["CFBundleExecutable"] as? String)?.nonEmpty
            ?? String(appDirectory.lastPathComponent.dropLast(4))
        let bundle = options.bundleId.trimmed
        let name = options.displayName.trimmed
        let version = options.version.trimmed
        let build = options.build.trimmed
        let minVersion = options.minVersion.trimmed
        if !bundle.isEmpty { plist["CFBundleIdentifier"] = bundle }
        if !name.isEmpty {
            plist["CFBundleDisplayName"] = name
            plist["CFBundleName"] = name
        }
        if !version.isEmpty { plist["CFBundleShortVersionString"] = version }
        if !build.isEmpty { plist["CFBundleVersion"] = build }
        if !minVersion.isEmpty { plist["MinimumOSVersion"] = minVersion }
        let output = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try output.write(to: infoURL, options: .atomic)
        return PatchedAppInfo(
            bundleId: (plist["CFBundleIdentifier"] as? String) ?? bundle,
            version: (plist["CFBundleShortVersionString"] as? String) ?? version,
            build: (plist["CFBundleVersion"] as? String) ?? build,
            minOs: (plist["MinimumOSVersion"] as? String) ?? minVersion,
            executableName: executable
        )
    }

    static func zip(directory: URL, to outputURL: URL) throws {
        try? fm.removeItem(at: outputURL)
        try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let archive: Archive
        do {
            archive = try Archive(url: outputURL, accessMode: .create)
        } catch {
            throw AppError.message("No se pudo crear la IPA firmada.")
        }
        let basePath = directory.standardizedFileURL.path
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [],
            errorHandler: nil
        ) else {
            throw AppError.message("No se pudo recorrer la carpeta extraída.")
        }
        var urls: [URL] = []
        for case let url as URL in enumerator {
            let relative = String(url.standardizedFileURL.path.dropFirst(basePath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if relative.isEmpty || relative.contains("__MACOSX") { continue }
            urls.append(url)
        }
        for url in urls {
            let relative = String(url.standardizedFileURL.path.dropFirst(basePath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            do {
                try archive.addEntry(with: relative, fileURL: url, compressionMethod: .deflate)
            } catch {
                throw AppError.message("No se pudo empaquetar \(relative): \(error.localizedDescription)")
            }
        }
    }

    private static func isInfoPlist(path: String) -> Bool {
        let parts = path.split(separator: "/")
        guard parts.count == 3 else { return false }
        return parts[0].lowercased() == "payload"
            && parts[1].lowercased().hasSuffix(".app")
            && parts[2] == "Info.plist"
    }

    private static func readEntry(_ archive: Archive, entry: Entry, maxBytes: Int) throws -> Data {
        var data = Data()
        _ = try archive.extract(entry, consumer: { chunk in
            if data.count < maxBytes {
                let remaining = maxBytes - data.count
                if chunk.count <= remaining {
                    data.append(chunk)
                } else {
                    data.append(chunk.prefix(remaining))
                }
            }
        })
        return data
    }
}
