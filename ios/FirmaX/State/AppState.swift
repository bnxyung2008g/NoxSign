import Foundation
import Combine

@MainActor
final class AppState: ObservableObject {
    @Published var groups: [CertificateGroup] = []
    @Published var activeGroupID: UUID? {
        didSet {
            if let activeGroupID {
                UserDefaults.standard.set(activeGroupID.uuidString, forKey: Keys.activeGroup)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.activeGroup)
            }
        }
    }
    @Published var apps: [IPAItem] = []
    @Published var sources: [AppSource] = []
    @Published var sourceApps: [UUID: [SourceApp]] = [:]
    @Published var loadingSourceIDs: Set<UUID> = []
    @Published var toast: ToastMessage?
    @Published var downloadActive = false
    @Published var downloadName = ""
    @Published var downloadProgress: Double = 0
    @Published var useLocalIP: Bool {
        didSet {
            UserDefaults.standard.set(useLocalIP, forKey: Keys.useLocalIP)
        }
    }

    private enum Keys {
        static let activeGroup = "FirmaX.activeGroupID"
        static let useLocalIP = "FirmaX.useLocalIP"
    }

    var activeGroup: CertificateGroup? {
        guard let activeGroupID else { return nil }
        return groups.first(where: { $0.id == activeGroupID })
    }

    var signedCount: Int {
        apps.filter { $0.kind == .signed }.count
    }

    var storageText: String {
        ByteCountFormatter.string(fromByteCount: AppPaths.storageUsed(), countStyle: .file)
    }

    init() {
        AppPaths.ensure()
        self.useLocalIP = UserDefaults.standard.bool(forKey: Keys.useLocalIP)
        let loadedGroups = GroupStore.loadAll()
        self.groups = loadedGroups
        if let saved = UserDefaults.standard.string(forKey: Keys.activeGroup),
           let savedID = UUID(uuidString: saved),
           loadedGroups.contains(where: { $0.id == savedID }) {
            self.activeGroupID = savedID
        } else {
            self.activeGroupID = loadedGroups.first?.id
        }
        self.apps = AppState.loadLibrary()
        self.sources = AppState.loadSources()
    }

    // MARK: - Toast

    func showToast(_ text: String, style: ToastStyle = .success) {
        let message = ToastMessage(text: text, style: style)
        toast = message
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self else { return }
            if self.toast?.id == message.id {
                self.toast = nil
            }
        }
    }

    // MARK: - Groups

    func setActive(_ group: CertificateGroup) {
        activeGroupID = group.id
    }

    func refreshGroups() {
        groups = GroupStore.loadAll()
        if let activeGroupID, !groups.contains(where: { $0.id == activeGroupID }) {
            self.activeGroupID = groups.first?.id
        } else if activeGroupID == nil {
            activeGroupID = groups.first?.id
        }
    }

    func importGroup(name: String, p12URL: URL, profileURL: URL, password: String) async throws -> CertificateGroup {
        let p12Data: Data
        let profileData: Data
        do {
            p12Data = try Data(contentsOf: p12URL)
            profileData = try Data(contentsOf: profileURL)
        } catch {
            throw AppError.message("No se pudieron leer los archivos seleccionados: \(error.localizedDescription)")
        }
        let group = try await Task.detached(priority: .userInitiated) {
            try GroupStore.create(name: name, p12Data: p12Data, profileData: profileData, password: password)
        }.value
        groups.insert(group, at: 0)
        activeGroupID = group.id
        showToast("Grupo «\(group.name)» importado")
        return group
    }

    func deleteGroup(_ group: CertificateGroup) {
        GroupStore.delete(group.id)
        groups.removeAll(where: { $0.id == group.id })
        if activeGroupID == group.id {
            activeGroupID = groups.first?.id
        }
        showToast("Grupo eliminado", style: .info)
    }

    func saveEntitlements(_ text: String, for group: CertificateGroup) throws -> CertificateGroup {
        let hasEntitlements = try GroupStore.setEntitlements(text, for: group.id)
        var updated = group
        updated.hasEntitlements = hasEntitlements
        try? GroupStore.saveMeta(updated)
        if let index = groups.firstIndex(where: { $0.id == group.id }) {
            groups[index] = updated
        }
        return updated
    }

    // MARK: - Library

    private static func loadLibrary() -> [IPAItem] {
        guard let data = try? Data(contentsOf: AppPaths.libraryFile),
              let items = try? JSONDecoder().decode([IPAItem].self, from: data) else {
            return []
        }
        return items.filter { FileManager.default.fileExists(atPath: AppPaths.url(for: $0).path) }
    }

    private func saveLibrary() {
        if let data = try? JSONEncoder().encode(apps) {
            try? data.write(to: AppPaths.libraryFile, options: .atomic)
        }
    }

    private func addApp(_ item: IPAItem) {
        apps.removeAll(where: { $0.id == item.id })
        apps.insert(item, at: 0)
        saveLibrary()
    }

    func importIPAFile(_ url: URL) async {
        guard url.pathExtension.lowercased() == "ipa" else {
            showToast("Selecciona un archivo con extensión .ipa", style: .error)
            return
        }
        let originalName = url.lastPathComponent
        do {
            let staged = try AppPaths.stagePicked(url)
            defer { try? FileManager.default.removeItem(at: staged) }
            let item = try await Task.detached(priority: .userInitiated) {
                try IPAService.importIPA(from: staged, kind: .imported, signedWith: nil, originalName: originalName)
            }.value
            addApp(item)
            showToast("IPA importada: \(item.title)")
        } catch {
            showToast("No se pudo importar: \(error.localizedDescription)", style: .error)
        }
    }

    func downloadAndImport(urlString: String, suggestedName: String?) async {
        let trimmed = urlString.trimmed
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            showToast("URL de descarga inválida", style: .error)
            return
        }
        guard !downloadActive else { return }
        downloadActive = true
        downloadProgress = 0
        let baseName = suggestedName?.trimmed.nonEmpty ?? url.lastPathComponent
        let displayName = AppPaths.sanitizedIPA(baseName, fallback: "app.ipa")
        downloadName = displayName
        defer {
            downloadActive = false
            downloadProgress = 0
        }
        do {
            let tempURL = try await DownloadClient.download(url: url) { [weak self] progress in
                Task { @MainActor in
                    self?.downloadProgress = progress
                }
            }
            defer { try? FileManager.default.removeItem(at: tempURL) }
            let item = try await Task.detached(priority: .userInitiated) {
                try IPAService.importIPA(from: tempURL, kind: .imported, signedWith: nil, originalName: displayName)
            }.value
            addApp(item)
            showToast("IPA descargada: \(item.title)")
        } catch {
            showToast("No se pudo descargar: \(error.localizedDescription)", style: .error)
        }
    }

    func deleteApp(_ item: IPAItem) {
        let url = item.fileURL
        try? FileManager.default.removeItem(at: url)
        if let icon = AppPaths.iconURL(item.iconFile) {
            try? FileManager.default.removeItem(at: icon)
        }
        apps.removeAll(where: { $0.id == item.id })
        saveLibrary()
        showToast("IPA eliminada", style: .info)
    }

    // MARK: - Signing

    func sign(item: IPAItem, options: SignOptions, onProgress: @escaping (String) -> Void) async throws -> IPAItem {
        guard let group = activeGroup else {
            throw AppError.message("No hay un grupo activo. Importa un certificado y su perfil primero.")
        }
        guard options.validateBundleId() else {
            throw AppError.message("El Bundle ID no es válido. Usa letras, números, puntos y guiones (ej. com.ejemplo.app).")
        }
        guard FileManager.default.fileExists(atPath: item.fileURL.path) else {
            throw AppError.message("No se encontró la IPA en la biblioteca.")
        }
        let result = try await SigningService.sign(
            ipaURL: item.fileURL,
            originalFileName: item.fileName,
            options: options,
            group: group,
            progress: { message in
                DispatchQueue.main.async {
                    onProgress(message)
                }
            }
        )
        addApp(result.item)
        showToast("IPA firmada con «\(group.name)»")
        return result.item
    }

    // MARK: - Sources

    private static func loadSources() -> [AppSource] {
        guard let data = try? Data(contentsOf: AppPaths.sourcesFile),
              let list = try? JSONDecoder().decode([AppSource].self, from: data) else {
            return []
        }
        return list
    }

    private func saveSources() {
        if let data = try? JSONEncoder().encode(sources) {
            try? data.write(to: AppPaths.sourcesFile, options: .atomic)
        }
    }

    func addSource(urlString: String, name: String?) async throws -> AppSource {
        let trimmed = urlString.trimmed
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            throw AppError.message("URL de fuente inválida. Debe empezar con https:// o http://.")
        }
        let response = try await SourceService.fetch(url: url)
        let resolvedName = name?.trimmed.nonEmpty ?? response.name?.nonEmpty ?? url.host ?? "Fuente"
        let source = AppSource(
            id: UUID(),
            name: resolvedName,
            urlString: url.absoluteString,
            identifier: response.identifier,
            lastUpdated: Date(),
            appCount: response.apps?.count ?? 0
        )
        sources.insert(source, at: 0)
        sourceApps[source.id] = response.apps ?? []
        saveSources()
        showToast("Fuente agregada: \(source.name)")
        return source
    }

    func refreshSource(_ source: AppSource) async {
        guard !loadingSourceIDs.contains(source.id) else { return }
        guard let url = URL(string: source.urlString) else { return }
        loadingSourceIDs.insert(source.id)
        defer { loadingSourceIDs.remove(source.id) }
        do {
            let response = try await SourceService.fetch(url: url)
            let apps = response.apps ?? []
            sourceApps[source.id] = apps
            if let index = sources.firstIndex(where: { $0.id == source.id }) {
                sources[index].appCount = apps.count
                sources[index].identifier = response.identifier ?? sources[index].identifier
                sources[index].lastUpdated = Date()
            }
            saveSources()
        } catch {
            showToast("No se pudo actualizar la fuente: \(error.localizedDescription)", style: .error)
        }
    }

    func removeSource(_ source: AppSource) {
        sources.removeAll(where: { $0.id == source.id })
        sourceApps.removeValue(forKey: source.id)
        saveSources()
        showToast("Fuente eliminada", style: .info)
    }

    func downloadSourceApp(_ app: SourceApp, version: SourceVersion, source: AppSource?) async {
        guard let download = version.downloadURL?.nonEmpty else {
            showToast("Esta versión no tiene enlace de descarga.", style: .error)
            return
        }
        let baseURL = source.flatMap { URL(string: $0.urlString) }
        guard let url = URL(string: download, relativeTo: baseURL)?.absoluteURL else {
            showToast("El enlace de descarga no es válido.", style: .error)
            return
        }
        let versionText = version.version?.nonEmpty ?? "app"
        let name = AppPaths.sanitizedIPA("\(app.displayName)-\(versionText).ipa")
        await downloadAndImport(urlString: url.absoluteString, suggestedName: name)
    }

    func cleanupTemps() {
        AppPaths.cleanupTemporaryFiles()
        showToast("Archivos temporales eliminados")
    }
}
