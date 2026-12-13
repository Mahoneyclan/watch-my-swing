// Remembers the linked device in the Keychain (this device only), so later sessions link by themselves.
import Foundation
import Security

protocol PairStore: Sendable {
    func load() throws -> PairedDevice?
    func save(_ device: PairedDevice) throws
    func delete() throws
}

struct KeychainError: Error, CustomStringConvertible {
    let status: OSStatus
    var description: String { "Keychain error \(status)" }
}

struct KeychainPairStore: PairStore {
    // Stored names: permanent, never rename.
    private let service = "com.mahoney.watchmyswing.link"
    private let account = "pairedDevice"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func load() throws -> PairedDevice? {
        var search = query
        search[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }   // Not linked yet.
        guard status == errSecSuccess, let data = item as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(PairedDevice.self, from: data)
    }

    func save(_ device: PairedDevice) throws {
        try delete()
        var add = query
        add[kSecValueData as String] = try JSONEncoder().encode(device)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
