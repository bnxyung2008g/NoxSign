import Foundation
import Zsign

struct SignResult: Sendable {
    let item: IPAItem
    let groupName: String
    let bundleId: String
    let version: String
    let warnings: [String]
}

enum SigningService {
    static func sign(
        ipaURL: URL,
        originalFileName: String,
        options: SignOptions,
        group: CertificateGroup,
        progress: @escaping (String) -> Void
    ) async throws -> SignResult {
        let password = GroupStore.password(for: group.id)
        return try await Task.detached(priority: .userInitiated) {
            try performSign(
                ipaURL: ipaURL,
                originalFileName: originalFileName,
                options: options,
                group: group,
                password: password,
                progress: progress
            )
        }.value
    }

    private static func performSign(
        ipaURL: URL,
        originalFileName: String,
        options: SignOptions,
        group: CertificateGroup,
        password: String,
        progress: (String) -> Void
    ) throws -> SignResult {
        let fm = FileManager.default
        AppPaths.ensure()
        let work = AppPaths.workDir.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        if let expiry = group.expiryDate, expiry < Date() {
            throw AppError.message("El grupo activo está vencido. Importa un certificado y perfil vigentes.")
        }
        let p12URL = GroupStore.p12URL(for: group.id)
        let profileURL = GroupStore.profileURL(for: group.id)
        guard fm.fileExists(atPath: p12URL.path), fm.fileExists(atPath: profileURL.path) else {
            throw AppError.message("Faltan los archivos del grupo activo. Elimínalo e impórtalo de nuevo.")
        }
        let entitlementsURL = GroupStore.entitlementsURL(for: group.id)
        let entitlementsPath = fm.fileExists(atPath: entitlementsURL.path) ? entitlementsURL.path : ""

        progress("Descomprimiendo IPA…")
        let extracted = work.appendingPathComponent("extracted", isDirectory: true)
        try IPAService.extract(ipaURL: ipaURL, to: extracted)
        let appDir = try IPAService.findAppDirectory(in: extracted)
        let patched = try IPAService.patchInfoPlist(appDirectory: appDir, options: options)

        guard CertificateService.profileSupports(bundleId: patched.bundleId, appID: group.appID) else {
            throw AppError.message("El perfil del grupo «\(group.name)» (\(group.appID)) no coincide con el bundle «\(patched.bundleId)». Cambia el Bundle ID o usa otro grupo activo.")
        }

        var signingEntitlementsPath = entitlementsPath
        var concreteAppID: String?
        if !entitlementsPath.isEmpty {
            if let entData = try? Data(contentsOf: entitlementsURL),
               let entPlist = try? PropertyListSerialization.propertyList(from: entData, options: [], format: nil) as? [String: Any] {
                let concretized = concretizeWildcards(entPlist, bundleId: patched.bundleId, teamID: group.teamID)
                if concretized.changed {
                    let outURL = work.appendingPathComponent("entitlements.plist")
                    let outData = try PropertyListSerialization.data(fromPropertyList: concretized.entitlements, format: .xml, options: 0)
                    try outData.write(to: outURL)
                    signingEntitlementsPath = outURL.path
                    concreteAppID = concretized.entitlements["application-identifier"] as? String
                }
            }
        } else if let profileData = try? Data(contentsOf: profileURL),
                  let parsed = CertificateService.profileEntitlements(data: profileData) {
            let teamID = parsed.teamID.isEmpty ? group.teamID : parsed.teamID
            let concretized = concretizeWildcards(parsed.entitlements, bundleId: patched.bundleId, teamID: teamID)
            if concretized.changed {
                let outURL = work.appendingPathComponent("entitlements.plist")
                let outData = try PropertyListSerialization.data(fromPropertyList: concretized.entitlements, format: .xml, options: 0)
                try outData.write(to: outURL)
                signingEntitlementsPath = outURL.path
                concreteAppID = concretized.entitlements["application-identifier"] as? String
            }
        }

        if let dylib = options.dylibPath {
            progress("Inyectando dylib…")
            let frameworksDir = appDir.appendingPathComponent("Frameworks", isDirectory: true)
            try fm.createDirectory(at: frameworksDir, withIntermediateDirectories: true)
            var dylibName = AppPaths.safeName(dylib.lastPathComponent, fallback: "Tweak.dylib")
            if !dylibName.lowercased().hasSuffix(".dylib") { dylibName += ".dylib" }
            let destination = frameworksDir.appendingPathComponent(dylibName)
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.copyItem(at: dylib, to: destination)
            let executablePath = appDir.appendingPathComponent(patched.executableName).path
            guard fm.fileExists(atPath: executablePath) else {
                throw AppError.message("No se encontró el ejecutable de la app para inyectar la dylib.")
            }
            let injected = Zsign.injectDyLib(
                appExecutable: executablePath,
                with: "@executable_path/Frameworks/\(dylibName)",
                weak: true
            )
            guard injected else {
                throw AppError.message("No se pudo inyectar la dylib en el ejecutable.")
            }
        }

        progress("Firmando con zsign…")
        let signed = Zsign.sign(
            appPath: appDir.path,
            provisionPath: profileURL.path,
            p12Path: p12URL.path,
            p12Password: password,
            entitlementsPath: signingEntitlementsPath,
            customIdentifier: options.bundleId.trimmed,
            customName: options.displayName.trimmed,
            customVersion: options.version.trimmed,
            adhoc: false,
            removeProvision: false,
            completion: { _ in }
        )
        guard signed else {
            throw AppError.message("zsign no pudo firmar la IPA. Revisa el certificado, la contraseña, el perfil y que el App ID sea compatible.")
        }

        let embeddedProfile = appDir.appendingPathComponent("embedded.mobileprovision")
        if !fm.fileExists(atPath: embeddedProfile.path) {
            try fm.copyItem(at: profileURL, to: embeddedProfile)
        }
        let executableURL = appDir.appendingPathComponent(patched.executableName)
        guard fm.fileExists(atPath: embeddedProfile.path), fm.fileExists(atPath: executableURL.path) else {
            throw AppError.message("La firma terminó pero falta el ejecutable o el perfil embebido. Prueba con otra IPA o revisa el grupo activo.")
        }

        progress("Empaquetando IPA firmada…")
        let output = work.appendingPathComponent("signed.ipa")
        try IPAService.zip(directory: extracted, to: output)

        progress("Guardando en la biblioteca…")
        let baseName = (originalFileName as NSString).deletingPathExtension
        let outputName = AppPaths.sanitizedIPA("\(AppPaths.safeName(baseName, fallback: "app"))-firmada.ipa")
        let item = try IPAService.importIPA(
            from: output,
            kind: .signed,
            signedWith: group.name,
            originalName: outputName
        )

        var warnings: [String] = []
        if group.isWildcard {
            if let concreteAppID {
                warnings.append("El perfil es comodín (\(group.appID)): se fijó application-identifier en «\(concreteAppID)» para el bundle \(patched.bundleId).")
            } else {
                warnings.append("El perfil es comodín (\(group.appID)): el App ID se adapta al bundle elegido.")
            }
        }
        return SignResult(
            item: item,
            groupName: group.name,
            bundleId: patched.bundleId,
            version: patched.version,
            warnings: warnings
        )
    }

    private static func concretizeWildcards(
        _ entitlements: [String: Any],
        bundleId: String,
        teamID: String
    ) -> (entitlements: [String: Any], changed: Bool) {
        var result = entitlements
        var changed = false

        func concrete(_ value: String) -> String? {
            guard value.contains("*") else { return nil }
            changed = true
            if value == "*" {
                return teamID.isEmpty ? bundleId : "\(teamID).\(bundleId)"
            }
            if value.hasSuffix(".*") {
                return String(value.dropLast()) + bundleId
            }
            guard let index = value.lastIndex(of: "*") else { return nil }
            return String(value[..<index]) + bundleId + String(value[value.index(after: index)...])
        }

        for key in ["application-identifier", "com.apple.application-identifier"] {
            if let value = result[key] as? String, let replaced = concrete(value) {
                result[key] = replaced
            }
        }
        if let groups = result["keychain-access-groups"] as? [String] {
            result["keychain-access-groups"] = groups.map { concrete($0) ?? $0 }
        }
        return (result, changed)
    }
}
