import Foundation
import Darwin

enum CoreBridgeError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let value): return value }
    }
}

// All pipe I/O is serialized off the main actor; no shell or network service is involved.
actor CoreBridge {
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private let executableURL: URL?
    private let safety: SafetyConfiguration?

    init(executableURL: URL? = nil, safety: SafetyConfiguration? = nil) {
        self.executableURL = executableURL
        self.safety = safety
    }

    func request<T: Decodable & Sendable>(_ request: BridgeRequest, as: T.Type) throws -> T {
        if process == nil { try launch() }
        guard let process, process.isRunning, let input, let output else {
            throw CoreBridgeError.message("核心程序已停止。请重新启动应用；未导出的修改可能丢失。")
        }
        let data = try JSONEncoder().encode(request)
        try input.write(contentsOf: data + Data([10]))
        let deadline = Date().addingTimeInterval(30)
        while !buffer.contains(10) {
            var descriptor = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let remaining = max(0, deadline.timeIntervalSinceNow * 1000)
            let ready = poll(&descriptor, 1, Int32(remaining))
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else {
                process.terminate()
                throw CoreBridgeError.message("核心程序响应超时。请重新启动应用。")
            }
            // read(upToCount:) waits to fill its count on macOS pipes; availableData reads one available chunk.
            let chunk = output.availableData
            guard !chunk.isEmpty else {
                throw CoreBridgeError.message("核心程序意外退出。请重新启动应用。")
            }
            buffer.append(chunk)
            guard buffer.count < 4 * 1024 * 1024 else {
                process.terminate()
                throw CoreBridgeError.message("核心程序响应过大。")
            }
        }
        let end = buffer.firstIndex(of: 10)!
        let line = buffer.prefix(upTo: end)
        buffer.removeSubrange(...end)
        let response = try JSONDecoder().decode(BridgeResponse<T>.self, from: line)
        guard response.ok, let result = response.data else {
            throw CoreBridgeError.message(response.error ?? "核心程序返回了无效数据。")
        }
        return result
    }

    private func launch() throws {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/PKHeXMac.Bridge")
        let development = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("dist/PKHeX for Mac.app/Contents/Helpers/PKHeXMac.Bridge")
        let url = executableURL ?? (FileManager.default.isExecutableFile(atPath: bundled.path) ? bundled : development)
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            throw CoreBridgeError.message("找不到 PKHeX 核心程序。请运行 scripts/build.sh，再打开 dist 中的应用。")
        }
        let child = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        child.executableURL = url
        if let safety { child.arguments = ["--safety-directory", safety.directory.path, "--session-id", safety.sessionId] }
        child.standardInput = stdin
        child.standardOutput = stdout
        child.standardError = FileHandle.nullDevice
        try child.run()
        // Close unused endpoints so process exit produces EOF rather than a hanging read.
        try stdin.fileHandleForReading.close()
        try stdout.fileHandleForWriting.close()
        process = child
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    deinit {
        try? input?.close()
        if let process, process.isRunning { process.terminate() }
    }
}
