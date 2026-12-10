import CryptoKit
import Foundation
import os
import Security

/// Supplies the per-install secret used to authenticate `config.json` (HMAC-SHA256 over the exact
/// bytes AirTouch wrote). A config whose MAC is missing or wrong was not written by this install of
/// AirTouch (another same-user process, or a pre-2.0.4 version) and is put through the import lock
/// before any of its rules can run with AirTouch's Accessibility grant.
public protocol ConfigIntegrityKeyProviding: Sendable {
    /// Returns the key, creating it on first use. `nil` means no key is available (Keychain locked,
    /// access denied, ...): loads are then treated as unverified and saves are written unsigned.
    func integrityKey() -> SymmetricKey?
}

/// In-memory key. Used by tests and for every config path other than `ConfigStore.defaultConfigURL`,
/// so test runs never touch the user's Keychain.
public final class EphemeralConfigIntegrityKeyProvider: ConfigIntegrityKeyProviding {
    private let key: SymmetricKey?

    public init(key: SymmetricKey? = SymmetricKey(size: .bits256)) {
        self.key = key
    }

    public func integrityKey() -> SymmetricKey? { key }

    /// One process-wide key for non-default config URLs (save → load round-trips within a process).
    public static let processWide = EphemeralConfigIntegrityKeyProvider()
}

/// Stores the 256-bit HMAC key as a generic password in the user's login Keychain.
///
/// This is the ONLY place in Sources/ allowed to call the Keychain (`scripts/security_checks.sh`
/// enforces it). The item is created by AirTouch itself, so the Keychain ACL trusts only AirTouch's
/// code signature: another app reading or replacing it triggers a user prompt. If the item is
/// deleted, a new key is generated and the existing config simply fails verification (fail-safe lock).
public final class KeychainConfigIntegrityKeyProvider: ConfigIntegrityKeyProviding {
    static let service = "io.github.anilatasever.airtouch.config-integrity"
    static let account = "config-hmac-key-v1"
    private static let keyByteCount = 32

    public static let shared = KeychainConfigIntegrityKeyProvider()

    private let cache = OSAllocatedUnfairLock<SymmetricKey?>(initialState: nil)

    private init() {}

    public func integrityKey() -> SymmetricKey? {
        cache.withLock { cached in
            if let cached { return cached }
            let key = Self.readKey() ?? Self.createKey()
            cached = key
            return key
        }
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func readKey() -> SymmetricKey? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              data.count == keyByteCount else {
            return nil
        }
        return SymmetricKey(data: data)
    }

    private static func createKey() -> SymmetricKey? {
        let key = SymmetricKey(size: .bits256)
        var attributes = baseQuery()
        attributes[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        attributes[kSecAttrLabel as String] = "AirTouch settings integrity key"
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecSuccess {
            return key
        }
        if status == errSecDuplicateItem {
            // Raced with another AirTouch instance, or an unreadable item exists: use whatever is stored.
            return readKey()
        }
        return nil
    }
}

public enum ConfigIntegrity {
    /// Sidecar file next to the config holding the hex HMAC-SHA256 of the config bytes.
    public static func macFileName(forConfigFileName name: String) -> String {
        name + ".hmac"
    }

    /// Keychain-backed key for the real config path, process-local key for any other path.
    public static func defaultKeyProvider(for url: URL) -> any ConfigIntegrityKeyProviding {
        if url.standardizedFileURL.path == ConfigStore.defaultConfigURL.standardizedFileURL.path {
            return KeychainConfigIntegrityKeyProvider.shared
        }
        return EphemeralConfigIntegrityKeyProvider.processWide
    }

    public static func mac(for data: Data, key: SymmetricKey) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: data, using: key))
    }

    static func encodeMAC(_ mac: Data) -> Data {
        Data(mac.map { String(format: "%02x", $0) }.joined().utf8)
    }

    /// Constant-time verification of a stored hex MAC against `data`.
    static func verify(data: Data, storedHexMAC: Data?, key: SymmetricKey?) -> Bool {
        guard let key, let storedHexMAC, storedHexMAC.count == 64,
              let mac = decodeHex(storedHexMAC) else {
            return false
        }
        return HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: data, using: key)
    }

    private static func decodeHex(_ hex: Data) -> Data? {
        var out = Data()
        out.reserveCapacity(hex.count / 2)
        var iterator = hex.makeIterator()
        while let hi = iterator.next() {
            guard let lo = iterator.next(), let h = nibble(hi), let l = nibble(lo) else { return nil }
            out.append(h << 4 | l)
        }
        return out
    }

    private static func nibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 0x30...0x39: return c - 0x30
        case 0x61...0x66: return c - 0x61 + 10
        default: return nil
        }
    }
}
