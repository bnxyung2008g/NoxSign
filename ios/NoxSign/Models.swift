import Foundation

enum AppInfo {
    static let name = "NoxSign"
    static let tagline = "IPA SIGNER · ON-DEVICE"
    static let version: String = {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }()
}

enum AppError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text):
            return text
        }
    }
}

struct CertificateGroup: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var teamID: String
    var appID: String
    var profileName: String
    var certCommonName: String
    var createdDate: Date
    var certExpires: Date?
    var profileExpires: Date?
    var deviceCount: Int
    var provisionsAllDevices: Bool
    var hasEntitlements: Bool

    var expiryDate: Date? {
        [certExpires, profileExpires].compactMap { $0 }.min()
    }

    var isExpired: Bool {
        guard let expiryDate else { return false }
        return expiryDate < Date()
    }

    var daysLeft: Int? {
        guard let expiryDate else { return nil }
        return Calendar.current.dateComponents([.day], from: Date(), to: expiryDate).day
    }

    var isWildcard: Bool {
        let suffix = appID.split(separator: ".", maxSplits: 1).last.map(String.init) ?? appID
        return suffix == "*" || suffix.hasPrefix("*") || suffix.hasSuffix("*")
    }

    var deviceSummary: String {
        if provisionsAllDevices { return "Enterprise / todos los dispositivos" }
        return "\(deviceCount) dispositivos registrados"
    }
}

struct IPAItem: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case imported
        case signed

        var label: String {
            switch self {
            case .imported: return "Importada"
            case .signed: return "Firmada"
            }
        }
    }

    let id: UUID
    var fileName: String
    var storedName: String
    var kind: Kind
    var title: String
    var bundleId: String
    var version: String
    var build: String
    var minOs: String
    var size: Int64
    var addedDate: Date
    var iconFile: String?
    var signedWith: String?

    var fileURL: URL {
        AppPaths.url(for: self)
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var versionSummary: String {
        if build.isEmpty { return version.isEmpty ? "—" : version }
        return "\(version.isEmpty ? "—" : version) (\(build))"
    }
}

struct SignOptions: Sendable {
    var bundleId: String = ""
    var displayName: String = ""
    var version: String = ""
    var build: String = ""
    var minVersion: String = ""
    var dylibPath: URL?

    var targetBundleId: String {
        bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func validateBundleId() -> Bool {
        let value = targetBundleId
        if value.isEmpty { return true }
        guard value.contains("."), !value.contains(".."), value.count <= 155 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}

struct SourceIndexResponse: Codable, Sendable {
    var name: String?
    var identifier: String?
    var apps: [SourceApp]?
}

struct SourceApp: Codable, Hashable, Identifiable, Sendable {
    var name: String?
    var bundleIdentifier: String?
    var developerName: String?
    var subtitle: String?
    var localizedDescription: String?
    var iconURL: String?
    var tintColor: String?
    var versions: [SourceVersion]?

    var id: String {
        "\(bundleIdentifier ?? "")|\(name ?? "")|\(versions?.first?.downloadURL ?? "")"
    }

    var displayName: String {
        name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "App"
    }

    var bundleID: String {
        bundleIdentifier ?? ""
    }
}

struct SourceVersion: Codable, Hashable, Sendable {
    var version: String?
    var date: String?
    var downloadURL: String?
    var size: Int64?
    var minOSVersion: String?
    var localizedDescription: String?

    var sizeText: String {
        guard let size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

struct AppSource: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var urlString: String
    var identifier: String?
    var lastUpdated: Date?
    var appCount: Int

    var host: String {
        URL(string: urlString)?.host ?? urlString
    }
}

struct InstallSession: Identifiable {
    let id: UUID
    let item: IPAItem
    let manifestURL: String
    let installURL: String
    let hostDisplay: String
    let port: UInt16

    var installPageURL: String {
        "http://\(hostDisplay):\(port)/install"
    }
}

struct RegisteredDevice: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var udid: String
    var name: String
    var model: String
    var iosVersion: String
    var note: String
    var addedDate: Date
    var source: String

    var detailLine: String {
        var parts: [String] = []
        if !model.isEmpty { parts.append(model) }
        if !iosVersion.isEmpty { parts.append("iOS \(iosVersion)") }
        return parts.joined(separator: " · ")
    }
}

struct CapturedUDID: Identifiable, Equatable, Sendable {
    let id = UUID()
    let udid: String
    let product: String
    let version: String
}

struct GroupImportSeed: Identifiable {
    let id = UUID()
    var p12URL: URL?
    var p12Name: String?
    var profileURL: URL?
    var profileName: String?
}

enum ToastStyle {
    case success
    case error
    case info
}

struct ToastMessage: Identifiable {
    let id = UUID()
    let text: String
    let style: ToastStyle
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var nonEmpty: String? {
        trimmed.isEmpty ? nil : trimmed
    }

    var normalizedUDID: String {
        trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\t", with: "")
            .uppercased()
    }

    var isValidUDID: Bool {
        let value = normalizedUDID
        let patterns = [
            "^[0-9A-F]{40}$",
            "^[0-9A-F]{8}-[0-9A-F]{16}$",
            "^[0-9A-F]{12}-[0-9A-F]{16}$"
        ]
        return patterns.contains { value.range(of: $0, options: .regularExpression) != nil }
    }
}
