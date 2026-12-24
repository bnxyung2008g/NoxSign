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
    let devices: [String]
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
        guard let array = items as? [[String: Any]],
              let first = array.first(where: { $0[kSecImportItemIdentity as String] != nil }),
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
        let expires = certificateExpiry(certificate)
        return P12Info(commonName: summary, expires: expires)
    }

    private struct DERElement {
        let tag: UInt8
        let content: Data
    }

    private struct DERReader {
        private let bytes: [UInt8]
        private var offset = 0

        init(_ data: Data) {
            self.bytes = [UInt8](data)
        }

        mutating func next() -> DERElement? {
            guard offset + 2 <= bytes.count else { return nil }
            let tag = bytes[offset]
            offset += 1
            var length = Int(bytes[offset])
            offset += 1
            if length & 0x80 != 0 {
                let lengthBytes = length & 0x7F
                guard lengthBytes > 0, lengthBytes <= 4, offset + lengthBytes <= bytes.count else { return nil }
                length = 0
                for _ in 0..<lengthBytes {
                    length = (length << 8) | Int(bytes[offset])
                    offset += 1
                }
            }
            guard length >= 0, offset + length <= bytes.count else { return nil }
            let content = Data(bytes[offset..<(offset + length)])
            offset += length
            return DERElement(tag: tag, content: content)
        }
    }

    // SecCertificateCopyValues is macOS-only, so read notAfter from the DER-encoded certificate.
    private static func certificateExpiry(_ certificate: SecCertificate) -> Date? {
        let der = SecCertificateCopyData(certificate) as Data
        var outer = DERReader(der)
        guard let certificateSequence = outer.next(), certificateSequence.tag == 0x30 else { return nil }
        var certReader = DERReader(certificateSequence.content)
        guard let tbs = certReader.next(), tbs.tag == 0x30 else { return nil }
        var tbsReader = DERReader(tbs.content)
        guard var first = tbsReader.next() else { return nil }
        if first.tag == 0xA0 {
            guard let next = tbsReader.next() else { return nil }
            first = next
        }
        guard first.tag == 0x02,
              let signature = tbsReader.next(), signature.tag == 0x30,
              let issuer = tbsReader.next(), issuer.tag == 0x30,
              let validity = tbsReader.next(), validity.tag == 0x30 else { return nil }
        var validityReader = DERReader(validity.content)
        guard validityReader.next() != nil, let notAfter = validityReader.next() else { return nil }
        return parseX509Time(notAfter)
    }

    private static func parseX509Time(_ element: DERElement) -> Date? {
        guard let text = String(data: element.content, encoding: .ascii) else { return nil }
        let chars = Array(text)
        guard chars.last == "Z" else { return nil }
        if element.tag == 0x17 {
            guard chars.count == 11 || chars.count == 13,
                  let yy = Int(String(chars[0..<2])),
                  let month = Int(String(chars[2..<4])),
                  let day = Int(String(chars[4..<6])),
                  let hour = Int(String(chars[6..<8])),
                  let minute = Int(String(chars[8..<10])) else { return nil }
            let second: Int? = chars.count == 13 ? Int(String(chars[10..<12])) : 0
            guard let second else { return nil }
            let year = yy >= 50 ? 1900 + yy : 2000 + yy
            return makeUTCDate(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        }
        if element.tag == 0x18 {
            guard chars.count == 13 || chars.count == 15,
                  let year = Int(String(chars[0..<4])),
                  let month = Int(String(chars[4..<6])),
                  let day = Int(String(chars[6..<8])),
                  let hour = Int(String(chars[8..<10])),
                  let minute = Int(String(chars[10..<12])) else { return nil }
            let second: Int? = chars.count == 15 ? Int(String(chars[12..<14])) : 0
            guard let second else { return nil }
            return makeUTCDate(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        }
        return nil
    }

    private static func makeUTCDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
        return calendar.date(from: components)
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
            devices: devices,
            provisionsAllDevices: allDevices,
            getTaskAllow: getTaskAllow
        )
    }

    static func profileEntitlements(data: Data) -> (entitlements: [String: Any], teamID: String)? {
        guard let xml = extractPlist(from: data),
              let rawPlist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil),
              let plist = rawPlist as? [String: Any] else { return nil }
        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        let teamList = plist["TeamIdentifier"] as? [String] ?? []
        var teamID = teamList.first ?? ""
        if teamID.isEmpty,
           let appID = (entitlements["application-identifier"] as? String)
            ?? (entitlements["com.apple.application-identifier"] as? String),
           let dot = appID.firstIndex(of: ".") {
            teamID = String(appID[..<dot])
        }
        return (entitlements, teamID)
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
