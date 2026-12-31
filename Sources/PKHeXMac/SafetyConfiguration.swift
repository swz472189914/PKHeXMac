import Foundation

struct SafetyConfiguration: Sendable {
    let directory: URL
    let sessionId: String

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PKHeXMac", isDirectory: true)) {
        self.directory = directory
        sessionId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    var recoveryFile: URL { directory.appendingPathComponent("Recovery/\(sessionId).json") }

    func discardOwnRecovery() throws {
        if FileManager.default.fileExists(atPath: recoveryFile.path) {
            try FileManager.default.removeItem(at: recoveryFile)
        }
    }
}
