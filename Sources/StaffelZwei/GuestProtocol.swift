import Foundation

/// One JSON line from the guest agent. The Mac's virtual machine and the
/// iPhone's emulated guest run the same agent and speak the same protocol.
struct GuestReply: Decodable {
    let id: UUID?
    let ready: Bool?
    let cwd: String?
    let output: String?
    let failed: Bool?
    let files: [String: String]?
    let checks: Set<String>?
    let accepted: Bool?
    let error: String?
    let terminalOutput: Data?
    let terminalPrompt: Bool?
    let terminalClosed: Bool?
    let terminalDesktop: Bool?
}

struct GuestTerminalSize: Encodable, Equatable {
    var rows = 24
    var cols = 80
}

/// One JSON line to the guest agent.
struct GuestRequest: Encodable {
    let id: UUID
    let command: String
    let cwd: String
    let seed: [String: String]?
    let episode: Int
    let step: String?
    let answer: String?
    let desktop: String?
    let terminal: String?
    let terminalBytes: Data?
    let terminalSize: GuestTerminalSize?
}
