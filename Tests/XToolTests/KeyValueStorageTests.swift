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

#if !os(Windows)
@Test func directoryStorageHardensCredentialsWrittenByOlderVersionsBeforeReading() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let dataDirectory = root.appendingPathComponent("data", isDirectory: true)
    let credential = dataDirectory.appendingPathComponent("credential")
    defer { try? FileManager.default.removeItem(at: root) }

    try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
    try Data("legacy private key material".utf8).write(to: credential)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dataDirectory.path)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: credential.path)

    try withDependencies {
        $0.persistentDirectory = root
    } operation: {
        let storage = DirectoryStorage()
        #expect(try storage.data(forKey: "credential") == Data("legacy private key material".utf8))

        let directoryAttributes = try FileManager.default.attributesOfItem(atPath: dataDirectory.path)
        let fileAttributes = try FileManager.default.attributesOfItem(atPath: credential.path)
        let directoryMode = try #require(directoryAttributes[.posixPermissions] as? NSNumber)
        let fileMode = try #require(fileAttributes[.posixPermissions] as? NSNumber)
        #expect(directoryMode.intValue & 0o077 == 0)
        #expect(fileMode.intValue & 0o077 == 0)
    }
}

@Test func directoryStorageRejectsTraversalAndSymlinksWithoutTouchingTheirTargets() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let dataDirectory = root.appendingPathComponent("data", isDirectory: true)
    let outside = root.appendingPathComponent("outside-secret")
    let symlink = dataDirectory.appendingPathComponent("credential")
    defer { try? FileManager.default.removeItem(at: root) }

    try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
    try Data("outside private key".utf8).write(to: outside)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: outside.path)
    try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outside)

    try withDependencies {
        $0.persistentDirectory = root
    } operation: {
        let storage = DirectoryStorage()
        #expect(throws: KeyValueStorageError.self) { try storage.data(forKey: "../outside-secret") }
        #expect(throws: KeyValueStorageError.self) { try storage.setData(Data(), forKey: "..\\outside-secret") }
        #expect(throws: KeyValueStorageError.self) { try storage.data(forKey: "credential") }
        #expect(throws: KeyValueStorageError.self) { try storage.setData(Data(), forKey: "credential") }

        #expect(try Data(contentsOf: outside) == Data("outside private key".utf8))
        let attributes = try FileManager.default.attributesOfItem(atPath: outside.path)
        let mode = try #require(attributes[.posixPermissions] as? NSNumber)
        #expect(mode.intValue & 0o077 == 0o044)
    }
}
#endif
