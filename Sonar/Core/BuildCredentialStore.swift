import Foundation
#if os(iOS)
import Security
#endif

/// Reads playback parsing credentials from the local build resource first,
/// then falls back to Keychain for existing installations.
public struct BuildCredentialStore: CredentialStore {
    public let chkszKey: String?

    public init(bundle: Bundle = .main, fallback: CredentialStore = KeychainCredentialStore()) {
        self.init(
            resourceURL: bundle.url(forResource: "BuildCredentials", withExtension: "json"),
            fallback: fallback
        )
    }

    init(resourceURL: URL?, fallback: CredentialStore) {
        let bundled = try? Self.readBundledValue("chkszKey", at: resourceURL)
        #if os(iOS)
        self.chkszKey = Self.normalizedChkszKey(bundled) ?? Self.normalizedChkszKey(fallback.chkszKey)
        #else
        self.chkszKey = bundled ?? fallback.chkszKey
        #endif
    }

    private static func readBundledValue(_ name: String, at resourceURL: URL?) throws -> String? {
        guard let resourceURL else { return nil }
        let data = try Data(contentsOf: resourceURL)
        let values = try JSONDecoder().decode([String: String].self, from: data)
        let value = values[name]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }
}

#if os(iOS)
extension BuildCredentialStore {
    static func normalizedChkszKey(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty,
              value.utf8.count <= 4_096,
              value.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else {
            return nil
        }
        return value
    }

    static func bundledValue(_ name: String, bundle: Bundle = .main) throws -> String? {
        try readBundledValue(name, at: bundle.url(forResource: "BuildCredentials", withExtension: "json"))
    }
}

public struct FirstLaunchCredentialStore {
    public enum Field: Hashable {
        case chkszKey
        case netEaseCookie
    }

    public enum Failure: Error, LocalizedError {
        case invalidChkszKey
        case invalidNetEaseCookie
        case readFailed
        case writeFailed

        public var errorDescription: String? {
            switch self {
            case .invalidChkszKey: "请输入有效的 ChKSz API Key，不要包含空格或换行。"
            case .invalidNetEaseCookie: "请输入 MUSIC_U 登录值，或包含 MUSIC_U 的网易云 Cookie。"
            case .readFailed: "暂时无法读取本机凭据，请解锁设备后重试。"
            case .writeFailed: "凭据未能完整保存到本机钥匙串，请重试。"
            }
        }
    }

    private let readChkszKey: () throws -> String?
    private let readNetEaseCookie: () throws -> String?
    private let saveChkszKey: (String) throws -> Void
    private let saveNetEaseCookie: (String) throws -> Void

    public init() {
        let keychainStore = KeychainCredentialStore()
        let cookieStore = NetEaseCookieStore()
        self.init(
            readChkszKey: {
                if let bundled = BuildCredentialStore.normalizedChkszKey(try BuildCredentialStore.bundledValue("chkszKey")) {
                    return bundled
                }
                return try DeviceCredentialKeychain.read(service: keychainStore.service, account: "chkszKey")
            },
            readNetEaseCookie: { try cookieStore.configuredCookie() },
            saveChkszKey: { value in
                try DeviceCredentialKeychain.write(value, service: keychainStore.service, account: "chkszKey")
            },
            saveNetEaseCookie: { try cookieStore.save($0) }
        )
    }

    init(
        readChkszKey: @escaping () throws -> String?,
        readNetEaseCookie: @escaping () throws -> String?,
        saveChkszKey: @escaping (String) throws -> Void,
        saveNetEaseCookie: @escaping (String) throws -> Void
    ) {
        self.readChkszKey = readChkszKey
        self.readNetEaseCookie = readNetEaseCookie
        self.saveChkszKey = saveChkszKey
        self.saveNetEaseCookie = saveNetEaseCookie
    }

    public func missingFields() throws -> Set<Field> {
        do {
            var missing: Set<Field> = []
            if BuildCredentialStore.normalizedChkszKey(try readChkszKey()) == nil {
                missing.insert(.chkszKey)
            }
            if NetEaseCookieStore.normalized(try readNetEaseCookie()) == nil {
                missing.insert(.netEaseCookie)
            }
            return missing
        } catch {
            throw Failure.readFailed
        }
    }

    public func save(chkszKey: String?, netEaseCookie: String?) throws {
        let missing = try missingFields()
        var normalizedKey: String?
        var normalizedCookie: String?
        if missing.contains(.chkszKey) {
            guard let value = BuildCredentialStore.normalizedChkszKey(chkszKey) else {
                throw Failure.invalidChkszKey
            }
            normalizedKey = value
        }
        if missing.contains(.netEaseCookie) {
            guard let value = NetEaseCookieStore.normalized(netEaseCookie) else {
                throw Failure.invalidNetEaseCookie
            }
            normalizedCookie = value
        }
        do {
            if let normalizedKey { try saveChkszKey(normalizedKey) }
            if let normalizedCookie { try saveNetEaseCookie(normalizedCookie) }
        } catch {
            throw Failure.writeFailed
        }
        guard try missingFields().isEmpty else { throw Failure.writeFailed }
    }

    public func update(chkszKey: String?, netEaseCookie: String?) throws {
        let trimmedKey = chkszKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedCookie = netEaseCookie?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var normalizedKey: String?
        var normalizedCookie: String?
        if !trimmedKey.isEmpty {
            guard let value = BuildCredentialStore.normalizedChkszKey(trimmedKey) else {
                throw Failure.invalidChkszKey
            }
            normalizedKey = value
        }
        if !trimmedCookie.isEmpty {
            guard let value = NetEaseCookieStore.normalized(trimmedCookie) else {
                throw Failure.invalidNetEaseCookie
            }
            normalizedCookie = value
        }
        do {
            if let normalizedKey { try saveChkszKey(normalizedKey) }
            if let normalizedCookie { try saveNetEaseCookie(normalizedCookie) }
        } catch {
            throw Failure.writeFailed
        }
    }
}

enum DeviceCredentialKeychain {
    static func read(service: String, account: String) throws -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return value
    }

    static func write(_ value: String, service: String, account: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: Data(value.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = query.merging(attributes) { _, updated in updated }
            let insertionStatus = SecItemAdd(item as CFDictionary, nil)
            guard insertionStatus == errSecSuccess else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(insertionStatus))
            }
        } else if status != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    static func delete(service: String, account: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}
#endif
