#if os(macOS) || os(visionOS)
import Foundation
import Network
import CryptoKit

struct Telemetry: Codable {
    var time, fps, frameMS, memoryMB: Double
    var thermal: String
    var ball, velocity, spin, paddle, paddleVelocity: SIMD3<Float>
    var paddleTracked: Bool
    var mode: String
    var paused: Bool
    var device: String
    var contacts: Int
    var test: String
    var left, right: Int
}

enum MonitorPacket: Codable {
    case frame(Telemetry)
    case event(String)
    case result(String)
    case command(String)
}

enum MonitorLink {
    static func name(_ code: String) -> String { "Rally-" + code.prefix(2) }

    @MainActor static func make(_ code: String) -> MatchTransport {
        MatchTransport(serviceType: "_bbrallymon._tcp") {
            let options = NWProtocolTLS.Options()
            let identity = Data("BouncyBall.monitor.v1".utf8)
            let key = HMAC<SHA256>.authenticationCode(for: identity, using: SymmetricKey(data: Data(code.utf8)))
            let secret = key.withUnsafeBytes { DispatchData(bytes: $0) }
            let label = identity.withUnsafeBytes { DispatchData(bytes: $0) }
            sec_protocol_options_add_pre_shared_key(options.securityProtocolOptions, secret as __DispatchData, label as __DispatchData)
            sec_protocol_options_append_tls_ciphersuite(options.securityProtocolOptions, tls_ciphersuite_t(rawValue: TLS_PSK_WITH_AES_128_GCM_SHA256)!)
            return options
        }
    }
}

extension MatchTransport {
    func publish(_ packet: MonitorPacket) {
        if let bytes = try? JSONEncoder().encode(packet) { send(bytes) }
    }
}
#endif
