import Foundation
import Security

enum Keychain {
    private static let service = "com.bnxyung7.noxsign.credentials"

    static func set(_ value: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery.merge(attributes) { _, new in new }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw AppError.message("No se pudo guardar la contraseña en el Keychain (\(addStatus)).")
            }
        } else if updateStatus != errSecSuccess {
            throw AppError.message("No se pudo actualizar la contraseña en el Keychain (\(updateStatus)).")
        }
    }

    static func get(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum GroupStore {
    private static let fm = FileManager.default
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    static func passwordAccount(_ id: UUID) -> String {
        "group-\(id.uuidString.lowercased())"
    }

    static func directory(for id: UUID) -> URL {
        AppPaths.groupDirectory(id)
    }

    static func p12URL(for id: UUID) -> URL {
        directory(for: id).appendingPathComponent("cert.p12")
    }

    static func profileURL(for id: UUID) -> URL {
        directory(for: id).appendingPathComponent("profile.mobileprovision")
    }

    static func entitlementsURL(for id: UUID) -> URL {
        directory(for: id).appendingPathComponent("entitlements.plist")
    }

    private static func metaURL(for id: UUID) -> URL {
        directory(for: id).appendingPathComponent("meta.json")
    }

    static func loadAll() -> [CertificateGroup] {
        guard let entries = try? fm.contentsOfDirectory(
            at: AppPaths.groupsDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var groups: [CertificateGroup] = []
        for dir in entries {
            let meta = dir.appendingPathComponent("meta.json")
            guard let data = try? Data(contentsOf: meta),
                  let group = try? decoder.decode(CertificateGroup.self, from: data) else { continue }
            guard fm.fileExists(atPath: p12URL(for: group.id).path),
                  fm.fileExists(atPath: profileURL(for: group.id).path) else { continue }
            var fixed = group
            fixed.hasEntitlements = fm.fileExists(atPath: entitlementsURL(for: group.id).path)
            groups.append(fixed)
        }
        return groups.sorted { $0.createdDate > $1.createdDate }
    }

    static func create(name: String, p12Data: Data, profileData: Data, password: String) throws -> CertificateGroup {
        let inspected = try CertificateService.validateGroup(p12Data: p12Data, profileData: profileData, password: password)
        let id = UUID()
        let dir = directory(for: id)
        let group = CertificateGroup(
            id: id,
            name: name.trimmed.isEmpty ? inspected.profile.name : name.trimmed,
            teamID: inspected.profile.teamID,
            appID: inspected.profile.appID,
            profileName: inspected.profile.name,
            certCommonName: inspected.cert.commonName,
            createdDate: Date(),
            certExpires: inspected.cert.expires,
            profileExpires: inspected.profile.expires,
            deviceCount: inspected.profile.deviceCount,
            provisionsAllDevices: inspected.profile.provisionsAllDevices,
            hasEntitlements: false
        )
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var excluded = dir
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? excluded.setResourceValues(values)
            try p12Data.write(to: p12URL(for: id), options: .atomic)
            try profileData.write(to: profileURL(for: id), options: .atomic)
            try saveMeta(group)
            try Keychain.set(password, account: passwordAccount(id))
            return group
        } catch {
            try? fm.removeItem(at: dir)
            Keychain.delete(account: passwordAccount(id))
            throw error
        }
    }

    static func saveMeta(_ group: CertificateGroup) throws {
        let dir = directory(for: group.id)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encoder.encode(group)
        try data.write(to: metaURL(for: group.id), options: .atomic)
    }

    static func delete(_ id: UUID) {
        try? fm.removeItem(at: directory(for: id))
        Keychain.delete(account: passwordAccount(id))
    }

    static func password(for id: UUID) -> String {
        Keychain.get(account: passwordAccount(id)) ?? ""
    }

    static func provisionedUDIDs(for id: UUID) -> [String] {
        guard let data = try? Data(contentsOf: profileURL(for: id)),
              let info = try? CertificateService.parseProfile(data: data) else { return [] }
        return info.devices
    }

    static func entitlementsText(for id: UUID) -> String {
        let url = entitlementsURL(for: id)
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    static func setEntitlements(_ text: String, for id: UUID) throws -> Bool {
        let url = entitlementsURL(for: id)
        let trimmed = text.trimmed
        if trimmed.isEmpty {
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
            }
            return false
        }
        guard let data = trimmed.data(using: .utf8),
              let rawPlist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let parsed = rawPlist as? [String: Any],
              !parsed.isEmpty else {
            throw AppError.message("Los entitlements no son un plist de diccionario válido.")
        }
        let xml = try PropertyListSerialization.data(fromPropertyList: parsed, format: .xml, options: 0)
        try xml.write(to: url, options: .atomic)
        return true
    }
}
