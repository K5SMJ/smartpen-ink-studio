import Foundation
import Security

/// Which PIN may be sent without asking. Wrong tries can reset the pen, so the factory
/// PIN is only tried on an untouched try counter and never twice for the same pen.
public enum AutoPIN: Equatable {
    case saved(String), factory, ask

    public static let factoryPIN = "0000"

    public static func choose(savedPIN: String?, retry: UInt8, reset: UInt8, factoryTried: Bool) -> AutoPIN {
        guard Int(reset) - Int(retry) > 1 else { return .ask }
        if let savedPIN { return .saved(savedPIN) }
        return retry == 0 && !factoryTried ? .factory : .ask
    }
}

/// Remembered pen PINs in the login Keychain, one item per pen.
public struct PenPINStore {
    private let service: String

    public init(service: String = "com.k5smj.smartpen-ink-studio.pen-pin") {
        self.service = service
    }

    /// Looks for an item without reading the secret, so it never asks for Keychain access.
    public func hasPIN(for pen: String) throws -> Bool {
        var query = item(pen)
        query[kSecReturnAttributes] = true
        var result: CFTypeRef?
        return try found(SecItemCopyMatching(query as CFDictionary, &result))
    }

    public func pin(for pen: String) throws -> String? {
        var query = item(pen)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard try found(SecItemCopyMatching(query as CFDictionary, &result)), let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func save(_ pin: String, for pen: String) throws {
        let value = [kSecValueData: Data(pin.utf8)] as CFDictionary
        if try found(SecItemUpdate(item(pen) as CFDictionary, value)) { return }
        var new = item(pen)
        new[kSecValueData] = Data(pin.utf8)
        new[kSecAttrLabel] = "SmartPen Ink Studio pen PIN"
        _ = try found(SecItemAdd(new as CFDictionary, nil))
    }

    public func remove(for pen: String) throws {
        _ = try found(SecItemDelete(item(pen) as CFDictionary))
    }

    /// Adds PINs from the research app's file that the Keychain does not hold yet.
    /// The file is left as it is.
    @discardableResult
    public func importPINs(from file: URL) throws -> Int {
        guard FileManager.default.fileExists(atPath: file.path) else { return 0 }
        let pins = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
        var added = 0
        for (pen, pin) in pins where try !hasPIN(for: pen) {
            try save(pin, for: pen)
            added += 1
        }
        return added
    }

    private func item(_ pen: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: pen.lowercased()]
    }

    private func found(_ status: OSStatus) throws -> Bool {
        switch status {
        case errSecSuccess: return true
        case errSecItemNotFound: return false
        default: throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}
