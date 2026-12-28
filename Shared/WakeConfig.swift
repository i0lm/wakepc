import Foundation

struct WakeConfig: Codable, Equatable, Sendable {
    var name: String
    var macAddress: String
    var ipAddress: String
    var broadcastAddress: String

    static let `default` = WakeConfig(
        name: "DESKTOP-Q9BEPOH",
        macAddress: "FC:34:97:16:D4:3F",
        ipAddress: "192.168.8.110",
        broadcastAddress: "192.168.8.255"
    )

    private static let storageKey = "WakePC.configuration.v1"

    /// The widget extension has its own sandbox and always uses the verified defaults.
    /// No App Group or paid capability is required.
    static func load() -> WakeConfig {
        #if WIDGET_EXTENSION
        return .default
        #else
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode(WakeConfig.self, from: data),
              let valid = try? saved.validated() else {
            return .default
        }
        return valid
        #endif
    }

    @discardableResult
    func save() throws -> WakeConfig {
        let valid = try validated()
        let data = try JSONEncoder().encode(valid)
        UserDefaults.standard.set(data, forKey: Self.storageKey)
        return valid
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    func validated() throws -> WakeConfig {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw WakeError.invalidConfiguration("Enter a name for your PC.")
        }
        let bytes = try Self.parseMAC(macAddress)
        let ip = ipAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let broadcast = broadcastAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidIPv4(ip), ip != "0.0.0.0", ip != "255.255.255.255" else {
            throw WakeError.invalidConfiguration("Enter a valid IPv4 address for your PC, such as 192.168.8.110.")
        }
        guard Self.isValidIPv4(broadcast), broadcast != "0.0.0.0" else {
            throw WakeError.invalidConfiguration("Enter a valid IPv4 broadcast address, such as 192.168.8.255.")
        }
        return WakeConfig(
            name: cleanName,
            macAddress: bytes.map { String(format: "%02X", Int($0)) }.joined(separator: ":"),
            ipAddress: ip,
            broadcastAddress: broadcast
        )
    }

    static func parseMAC(_ value: String) throws -> [UInt8] {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts: [Substring]
        if text.contains(":") {
            parts = text.split(separator: ":", omittingEmptySubsequences: false)
        } else if text.contains("-") {
            parts = text.split(separator: "-", omittingEmptySubsequences: false)
        } else {
            throw WakeError.invalidConfiguration("Enter a MAC address such as FC:34:97:16:D4:3F.")
        }

        let hex = Set("0123456789abcdefABCDEF")
        guard parts.count == 6 else {
            throw WakeError.invalidConfiguration("A MAC address must contain six pairs, such as FC:34:97:16:D4:3F.")
        }
        var bytes: [UInt8] = []
        for part in parts {
            guard part.count == 2, part.allSatisfy({ hex.contains($0) }),
                  let byte = UInt8(part, radix: 16) else {
                throw WakeError.invalidConfiguration("Enter a MAC address such as FC:34:97:16:D4:3F.")
            }
            bytes.append(byte)
        }
        // A device MAC address is unicast and cannot be all zeros.
        guard bytes.contains(where: { $0 != 0 }), (bytes[0] & 1) == 0 else {
            throw WakeError.invalidConfiguration("Enter the MAC address of your PC's Ethernet adapter.")
        }
        return bytes
    }

    static func isValidIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        let digits = Set("0123456789")
        return parts.allSatisfy { part in
            guard !part.isEmpty, part.count <= 3,
                  part.allSatisfy({ digits.contains($0) }),
                  let number = Int(part), number <= 255 else { return false }
            return part.count == 1 || !part.hasPrefix("0")
        }
    }
}

enum WakeError: LocalizedError, Sendable {
    case invalidConfiguration(String)
    case sendFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let message), .sendFailed(let message):
            return message
        }
    }
}

struct WakeRecord: Codable, Equatable, Sendable {
    let date: Date
    let succeeded: Bool
    let message: String

    private static let key = "WakePC.lastAttempt.v1"

    static func load() -> WakeRecord? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WakeRecord.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
