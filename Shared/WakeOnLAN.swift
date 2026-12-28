import Darwin
import Foundation
import Network

struct WakeTarget: Hashable, Sendable, CustomStringConvertible {
    let address: String
    let port: UInt16

    var description: String { "\(address):\(port)" }
}

struct WakeResult: Sendable {
    let sentAt: Date
    let broadcastTargets: [String]
    let unicastTargets: [String]
    let failures: [String]

    var summary: String {
        broadcastTargets.isEmpty ? "Direct packet sent" : "Magic packet sent"
    }

    var detail: String? {
        if broadcastTargets.isEmpty {
            return "iOS blocked the broadcast packets. A direct packet was sent to the PC's IP address, which may not wake a PC that is off."
        }
        return nil
    }
}

enum WakeOnLAN {
    static func magicPacket(macAddress: String) throws -> Data {
        let mac = try WakeConfig.parseMAC(macAddress)
        var packet = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 {
            packet.append(contentsOf: mac)
        }
        return packet
    }

    static func broadcastTargets(for config: WakeConfig) -> [WakeTarget] {
        let candidates = [
            WakeTarget(address: config.broadcastAddress, port: 9),
            WakeTarget(address: "255.255.255.255", port: 9),
            WakeTarget(address: config.broadcastAddress, port: 7),
            WakeTarget(address: "255.255.255.255", port: 7)
        ]
        var unique: [WakeTarget] = []
        for target in candidates where !unique.contains(target) {
            unique.append(target)
        }
        return unique
    }

    static func wake(_ configuration: WakeConfig) async throws -> WakeResult {
        let config = try configuration.validated()
        let packet = try magicPacket(macAddress: config.macAddress)
        let broadcasts = broadcastTargets(for: config)
        // Unicast does not require Apple's multicast entitlement. It is only a fallback:
        // it works when the network still knows how to reach the sleeping PC.
        let direct = WakeTarget(address: config.ipAddress, port: 9)

        var lastResult: WakeResult?
        for attempt in 0..<3 {
            try Task.checkCancellation()
            let result = try transmit(packet: packet, broadcasts: broadcasts, direct: direct)
            lastResult = result
            if !result.broadcastTargets.isEmpty {
                return result
            }
            // The first local-network operation can fail while iOS asks for permission.
            if attempt < 2 {
                try await Task.sleep(for: .milliseconds(600))
            }
        }

        if let result = lastResult, !result.unicastTargets.isEmpty {
            return result
        }
        let details = lastResult?.failures.joined(separator: "\n") ?? ""
        throw WakeError.sendFailed(
            "Couldn't send the wake signal. Connect to your home Wi-Fi and allow Local Network access for Wake PC in Settings."
            + (details.isEmpty ? "" : "\n\n" + details)
        )
    }

    private static func transmit(
        packet: Data,
        broadcasts: [WakeTarget],
        direct: WakeTarget
    ) throws -> WakeResult {
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            throw WakeError.sendFailed("Couldn't create a network socket: \(errorText(errno))")
        }
        defer { Darwin.close(fd) }

        var enabled: Int32 = 1
        let optionResult = setsockopt(
            fd, SOL_SOCKET, SO_BROADCAST,
            &enabled, socklen_t(MemoryLayout<Int32>.size)
        )
        guard optionResult == 0 else {
            throw WakeError.sendFailed("Couldn't enable broadcast: \(errorText(errno))")
        }

        var sentBroadcasts: [String] = []
        var sentDirect: [String] = []
        var failures: [String] = []

        for target in broadcasts {
            if let code = send(packet, to: target, socket: fd) {
                failures.append("\(target.description): \(errorText(code))")
            } else {
                sentBroadcasts.append(target.description)
            }
        }

        if let code = send(packet, to: direct, socket: fd) {
            if sentBroadcasts.isEmpty {
                failures.append("\(direct.description): \(errorText(code))")
            }
        } else {
            sentDirect.append(direct.description)
        }

        return WakeResult(
            sentAt: Date(),
            broadcastTargets: sentBroadcasts,
            unicastTargets: sentDirect,
            failures: failures
        )
    }

    /// Returns nil on success, or the POSIX error code.
    private static func send(_ packet: Data, to target: WakeTarget, socket fd: Int32) -> Int32? {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = target.port.bigEndian

        guard inet_pton(AF_INET, target.address, &address.sin_addr) == 1 else {
            return EINVAL
        }

        let count = packet.withUnsafeBytes { buffer -> Int in
            withUnsafePointer(to: address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    Darwin.sendto(
                        fd,
                        buffer.baseAddress,
                        buffer.count,
                        0,
                        socketAddress,
                        socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
        if count == packet.count { return nil }
        return count < 0 ? errno : EIO
    }
}

private func errorText(_ code: Int32) -> String {
    String(cString: strerror(code))
}

enum PCStatus: Equatable, Sendable {
    case unknown
    case checking
    case online
    case noResponse
    case localNetworkDenied

    var title: String {
        switch self {
        case .unknown: return "Not checked"
        case .checking: return "Checking…"
        case .online: return "Online"
        case .noResponse: return "No response"
        case .localNetworkDenied: return "Local Network access denied"
        }
    }
}

enum PCReachability {
    static func check(ipAddress: String) async -> PCStatus {
        await TCPProbe(ipAddress: ipAddress).run()
    }
}

/// All mutable state is confined to the serial queue.
private final class TCPProbe: @unchecked Sendable {
    private let queue = DispatchQueue(label: "WakePC.reachability")
    private let ipAddress: String
    private var connections: [NWConnection] = []
    private var continuation: CheckedContinuation<PCStatus, Never>?
    private var finished = false
    private var pending = 0
    private var denied = false

    init(ipAddress: String) {
        self.ipAddress = ipAddress
    }

    func run() async -> PCStatus {
        await withCheckedContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.start()
            }
        }
    }

    private func start() {
        let ports: [UInt16] = [445, 135, 3389]
        pending = ports.count

        for rawPort in ports {
            guard let port = NWEndpoint.Port(rawValue: rawPort) else { continue }
            let connection = NWConnection(
                host: NWEndpoint.Host(ipAddress),
                port: port,
                using: .tcp
            )
            connections.append(connection)
        }

        for (index, connection) in connections.enumerated() {
            connection.stateUpdateHandler = { [weak self] state in
                guard let self, !self.finished, self.connections.indices.contains(index) else { return }
                let connection = self.connections[index]
                switch state {
                case .ready:
                    self.finish(.online)
                case .waiting(let error):
                    if case .posix(let code) = error, code == .ECONNREFUSED {
                        self.finish(.online)
                    } else if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                        self.denied = true
                    }
                case .failed(let error):
                    if case .posix(let code) = error, code == .ECONNREFUSED {
                        self.finish(.online)
                    } else {
                        if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                            self.denied = true
                        }
                        self.pending -= 1
                        if self.pending == 0 {
                            self.finish(self.denied ? .localNetworkDenied : .noResponse)
                        }
                    }
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }

        queue.asyncAfter(deadline: .now() + 1.5) {
            // Retain the probe until the timeout so the continuation always completes.
            self.finish(self.denied ? .localNetworkDenied : .noResponse)
        }
    }

    private func finish(_ status: PCStatus) {
        guard !finished else { return }
        finished = true
        for connection in connections {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        connections.removeAll()
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(returning: status)
    }
}
