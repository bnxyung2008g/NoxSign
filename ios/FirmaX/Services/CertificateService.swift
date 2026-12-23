import Foundation
import Security

struct P12Info: Sendable {
    let commonName: String
    let expires: Date?
}

struct ProfileInfo: Sendable {
    let name: String
    let teamID: String
    let appID: String
    let expires: Date?
    let deviceCount: Int
    let provisionsAllDevices: Bool
    let getTaskAllow: Bool
}

enum CertificateService {
    struct Inspected {
        let cert: P12Info
        let profile: ProfileInfo
    }

    static func inspectP12(data: Data, password: String) throws -> P12Info {
        guard !data.isEmpty else {
            throw AppError.message("El archivo .p12 está vacío.")
        }
        let options: [String: Any] = [kSecImportExportPassphrase as String: password]
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess else {
            if status == errSecAuthFailed || status == errSecPkcs12VerifyFailure {
                throw AppError.message("Contraseña incorrecta o certificado .p12 inválido.")
            }
            throw AppError.message("No se pudo leer el certificado .p12 (código \(status)).")
        }
        guard let array = items as? [[String: Any]], let first = array.first,
              let identityValue = first[kSecImportItemIdentity as String] else {
            throw AppError.message("El archivo no contiene una identidad (certificado + clave privada).")
        }
        let identity = identityValue as! SecIdentity
        var certificate: SecCertificate?
        let copyStatus = SecIdentityCopyCertificate(identity, &certificate)
        guard copyStatus == errSecSuccess, let certificate else {
            throw AppError.message("No se pudo extraer el certificado del .p12.")
        }
        let summary = (SecCertificateCopySubjectSummary(certificate) as String?) ?? "Certificado"
        var expires: Date?
        if let values = SecCertificateCopyValues(
            certificate,
            [kSecOIDX509V1ValidityNotAfter] as CFArray,
            nil
        ) as? [String: Any],
           let entry = values[kSecOIDX509V1ValidityNotAfter as String] as? [String: Any] {
            let rawValue = entry[kSecPropertyKeyValue as String]
            if let number = rawValue as? NSNumber {
                expires = Date(timeIntervalSinceReferenceDate: number.doubleValue)
            } else if let date = rawValue as? Date {
                expires = date
            }
        }
        return P12Info(commonName: summary, expires: expires)
    }

    static func parseProfile(data: Data) throws -> ProfileInfo {
        guard !data.isEmpty else {
            throw AppError.message("El archivo .mobileprovision está vacío.")
        }
        guard let xml = extractPlist(from: data) else {
            throw AppError.message("El perfil no contiene un plist legible.")
        }
        guard let rawPlist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil),
              let plist = rawPlist as? [String: Any] else {
            throw AppError.message("No se pudo interpretar el archivo .mobileprovision.")
        }
        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        let teamList = plist["TeamIdentifier"] as? [String] ?? []
        let appID = (entitlements["application-identifier"] as? String)
            ?? (entitlements["com.apple.application-identifier"] as? String)
            ?? ""
        var teamID = teamList.first ?? ""
        if teamID.isEmpty, let dot = appID.firstIndex(of: ".") {
            teamID = String(appID[..<dot])
        }
        if appID.isEmpty {
            throw AppError.message("El perfil no incluye application-identifier.")
        }
        let expiration = plist["ExpirationDate"] as? Date
        let devices = plist["ProvisionedDevices"] as? [String] ?? []
        let allDevices = plist["ProvisionsAllDevices"] as? Bool ?? false
        let getTaskAllow = entitlements["get-task-allow"] as? Bool ?? false
        let name = (plist["Name"] as? String)?.nonEmpty ?? "Perfil de aprovisionamiento"
        return ProfileInfo(
            name: name,
            teamID: teamID,
            appID: appID,
            expires: expiration,
            deviceCount: devices.count,
            provisionsAllDevices: allDevices,
            getTaskAllow: getTaskAllow
        )
    }

    static func validateGroup(p12Data: Data, profileData: Data, password: String) throws -> Inspected {
        let cert = try inspectP12(data: p12Data, password: password)
        let profile = try parseProfile(data: profileData)
        let now = Date()
        if let exp = cert.expires, exp < now {
            throw AppError.message("El certificado del .p12 está vencido (\(exp.formatted(date: .abbreviated, time: .omitted))).")
        }
        if let exp = profile.expires, exp < now {
            throw AppError.message("El perfil .mobileprovision está vencido (\(exp.formatted(date: .abbreviated, time: .omitted))).")
        }
        if !profile.teamID.isEmpty, let dot = profile.appID.firstIndex(of: ".") {
            let prefix = String(profile.appID[..<dot])
            if prefix != profile.teamID {
                throw AppError.message("El Team ID del perfil (\(profile.teamID)) no coincide con su App ID (\(profile.appID)).")
            }
        }
        return Inspected(cert: cert, profile: profile)
    }

    static func profileSupports(bundleId: String, appID: String) -> Bool {
        let target = bundleId.trimmed
        guard !target.isEmpty, let dot = appID.firstIndex(of: ".") else { return false }
        let pattern = String(appID[appID.index(after: dot)...])
        if pattern == "*" { return true }
        if pattern.hasSuffix(".*") {
            let prefix = String(pattern.dropLast(1))
            return target.hasPrefix(prefix) || target == String(pattern.dropLast(2))
        }
        if pattern.hasPrefix("*.") {
            let suffix = String(pattern.dropFirst(1))
            return target.hasSuffix(suffix)
        }
        return target == pattern
    }

    private static func extractPlist(from data: Data) -> Data? {
        guard let start = data.range(of: Data("<?xml".utf8)) else { return nil }
        guard let end = data.range(of: Data("</plist>".utf8), options: .backwards) else { return nil }
        guard start.lowerBound < end.upperBound else { return nil }
        return data.subdata(in: start.lowerBound..<end.upperBound)
    }
}
