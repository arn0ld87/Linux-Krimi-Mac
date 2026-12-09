#if os(iOS)
import Foundation
import StaffelCore

/// The iPhone counterpart of the Mac's Virtualization.framework guest.
///
/// iOS has no hypervisor for apps, so the same Alpine guest agent runs as an
/// x86 build inside an emulator (see `EmulatorHost`). The line protocol and
/// the interface `AppModel` uses are the same as on the Mac.
final class LinuxGuest {
    typealias Reply = GuestReply
    typealias TerminalSize = GuestTerminalSize
    private typealias Request = GuestRequest

    private let directory: URL
    private let episode: Int
    private let host = EmulatorHost.shared
    private var pending: (UUID, CheckedContinuation<Reply, any Error>)?
    private var deadline: Task<Void, Never>?
    private var buffer = Data()
    private var bootLog = ""
    private var ready = false
    private var running = false
    private var bootFailure: String?
    var onTerminalEvent: ((Reply) -> Void)?

    private var disk: URL { directory.appendingPathComponent("linux-x86.raw") }

    init(directory: URL, episode: Int = 0) {
        self.directory = directory
        self.episode = episode
    }

    func connect(cwd: String, seed: [String: String]) async throws -> Reply {
        if ready {
            return try await exchange(command: "", cwd: cwd, seed: nil)
        }
        do {
            try prepareDisk()
            running = true
            host.onOutput = { [weak self] data in self?.receive(data) }
            host.onFailure = { [weak self] message in self?.bootFailure = message }
            try await host.start(disk: disk)
            // An emulated CPU boots slower than the Mac's virtual machine.
            let limit = ContinuousClock.now + .seconds(75)
            while !ready, bootFailure == nil, ContinuousClock.now < limit {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard ready else {
                throw EmulatorError(bootFailure ?? "Linux antwortet beim Start nicht. \(bootLog)")
            }
            return try await exchange(command: "", cwd: cwd, seed: seed)
        } catch {
            try? await stop()
            throw error
        }
    }

    func run(_ command: String, cwd: String) async throws -> Reply {
        guard ready else { throw EmulatorError("Linux ist noch nicht bereit.") }
        return try await exchange(command: command, cwd: cwd, seed: nil)
    }

    func answer(_ answer: String, for step: String, cwd: String) async throws -> Reply {
        try await exchange(command: "", cwd: cwd, seed: nil, step: step, answer: answer)
    }

    func desktop(_ action: String, cwd: String) async throws -> Reply {
        throw EmulatorError("Der Linux-Bildschirm steht nur auf dem Mac zur Verfügung.")
    }

    func openTerminal(cwd: String, size: TerminalSize, maintenance: Bool) async throws {
        _ = try await exchange(command: "", cwd: cwd, seed: nil,
                               terminal: maintenance ? "maintenance" : "start", terminalSize: size)
    }

    func sendTerminal(_ bytes: Data) {
        let chunkSize = 16 * 1024
        for start in stride(from: bytes.startIndex, to: bytes.endIndex, by: chunkSize) {
            let end = min(start + chunkSize, bytes.endIndex)
            sendTerminalEvent("input", bytes: bytes[start..<end])
        }
    }

    func resizeTerminal(_ size: TerminalSize) {
        sendTerminalEvent("resize", size: size)
    }

    private func sendTerminalEvent(_ action: String, bytes: Data? = nil, size: TerminalSize? = nil) {
        guard ready, var payload = try? JSONEncoder().encode(
            Request(id: UUID(), command: "", cwd: "", seed: nil, episode: episode, step: nil,
                    answer: nil, desktop: nil, terminal: action, terminalBytes: bytes, terminalSize: size)
        ) else { return }
        payload.append(0x0A)
        host.send(payload)
    }

    func stop() async throws {
        guard running else { return }
        running = false
        await host.shutdown()
        release()
    }

    /// The old image stays available next to the JSON backup after a reset.
    func withArchivedDisk(_ reset: () throws -> Void) throws {
        guard FileManager.default.fileExists(atPath: disk.path) else {
            try reset()
            return
        }
        let backup = directory.appendingPathComponent("linux-x86-backup-\(UUID().uuidString).raw")
        try FileManager.default.moveItem(at: disk, to: backup)
        do {
            try reset()
        } catch {
            try FileManager.default.moveItem(at: backup, to: disk)
            throw error
        }
    }

    private func prepareDisk() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: disk.path) {
            guard FileManager.default.createFile(atPath: disk.path, contents: nil,
                                                 attributes: [.posixPermissions: 0o600]) else {
                throw EmulatorError("Die virtuelle Festplatte konnte nicht angelegt werden.")
            }
            let file = try FileHandle(forWritingTo: disk)
            defer { try? file.close() }
            try file.truncate(atOffset: UInt64(EmulatorHost.diskSize))
        }
        let properties = try disk.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard properties.isRegularFile == true, properties.fileSize == EmulatorHost.diskSize else {
            throw EmulatorError("Die virtuelle Festplatte hat ein unerwartetes Format.")
        }
    }

    private func exchange(command: String, cwd: String, seed: [String: String]?,
                          step: String? = nil, answer: String? = nil,
                          terminal: String? = nil, terminalSize: TerminalSize? = nil) async throws -> Reply {
        guard pending == nil, running else {
            throw EmulatorError("Das Linux-Terminal ist belegt.")
        }
        let id = UUID()
        var encoded = try JSONEncoder().encode(Request(id: id, command: command, cwd: cwd, seed: seed,
                                                       episode: episode, step: step, answer: answer, desktop: nil,
                                                       terminal: terminal, terminalBytes: nil, terminalSize: terminalSize))
        encoded.append(0x0A)
        let reply = try await withCheckedThrowingContinuation { continuation in
            pending = (id, continuation)
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seed == nil ? 30 : 60))
                guard !Task.isCancelled, let self, self.pending?.0 == id else { return }
                self.finish(.failure(EmulatorError("Zeitlimit beim Warten auf Linux.")))
            }
            host.send(encoded)
        }
        host.scheduleSave()
        return reply
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        guard buffer.count < 2 * 1024 * 1024 else {
            buffer.removeAll()
            finish(.failure(EmulatorError("Die Linux-Antwort war zu groß.")))
            return
        }
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[..<newline])
            buffer.removeSubrange(...newline)
            guard let reply = try? JSONDecoder().decode(Reply.self, from: line) else {
                if !ready { bootLog = String((bootLog + String(decoding: line, as: UTF8.self) + "\n").suffix(1600)) }
                continue
            }
            if reply.ready == true {
                ready = true
            } else if reply.terminalOutput != nil || reply.terminalClosed == true {
                if reply.terminalPrompt == true { host.scheduleSave() }
                onTerminalEvent?(reply)
            } else if let pending, reply.id == pending.0 {
                if let error = reply.error {
                    finish(.failure(EmulatorError(error)))
                } else {
                    finish(.success(reply))
                }
            } else if !ready {
                bootFailure = reply.error
            }
        }
    }

    private func finish(_ result: Result<Reply, any Error>) {
        deadline?.cancel()
        deadline = nil
        let continuation = pending?.1
        pending = nil
        continuation?.resume(with: result)
    }

    private func release() {
        buffer.removeAll()
        bootLog = ""
        ready = false
        onTerminalEvent = nil
        bootFailure = nil
        finish(.failure(EmulatorError("Das emulierte Linux wurde beendet.")))
    }
}
#endif
