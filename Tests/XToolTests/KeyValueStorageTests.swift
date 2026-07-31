import Dependencies
import Foundation
import Testing
import XKit

@Test func directoryStorageProtectsSensitiveFilesAndSupportsIdempotentRemoval() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    try withDependencies {
        $0.persistentDirectory = root
    } operation: {
        let storage = DirectoryStorage()
        let secret = Data("private key material".utf8)
        try storage.setData(secret, forKey: "credential")
        #expect(try storage.data(forKey: "credential") == secret)

        #if !os(Windows)
        let directoryAttributes = try FileManager.default.attributesOfItem(
            atPath: root.appendingPathComponent("data").path
        )
        let fileAttributes = try FileManager.default.attributesOfItem(
            atPath: root.appendingPathComponent("data/credential").path
        )
        let directoryMode = try #require(directoryAttributes[.posixPermissions] as? NSNumber)
        let fileMode = try #require(fileAttributes[.posixPermissions] as? NSNumber)
        #expect(directoryMode.intValue & 0o077 == 0)
        #expect(fileMode.intValue & 0o077 == 0)
        #endif

        try storage.setData(nil, forKey: "credential")
        try storage.setData(nil, forKey: "credential")
        #expect(try storage.data(forKey: "credential") == nil)
    }
}
