import Foundation
import Testing
@testable import XKit

@Test func xcodeCloudArtifactDownloaderRejectsInvalidMetadataBeforeStartingNetwork() async throws {
    let network = XcodeCloudArtifactDownloadProbe()
    let downloader = XcodeCloudArtifactDownloader.configured(
        maximumFileSize: 16,
        transport: network.transport(events: [])
    )
    let directory = try makeXcodeCloudDownloadDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    for size: Int64? in [nil, 0, -1, 17] {
        let artifact = makeXcodeCloudArtifact(fileSize: size)
        await #expect(throws: XcodeCloudError.self) {
            _ = try await downloader.download(
                artifact,
                directory.appendingPathComponent("artifact-\(size ?? -2).ipa")
            )
        }
    }

    #expect(network.startCount == 0)
}

@Test func xcodeCloudArtifactDownloaderRejectsRedirectWithoutLeakingItsURL() async throws {
    let network = XcodeCloudArtifactDownloadProbe()
    let downloader = XcodeCloudArtifactDownloader.configured(
        maximumFileSize: 16,
        transport: network.transport(events: [.redirect(statusCode: 302)])
    )
    let directory = try makeXcodeCloudDownloadDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("redirect.ipa")

    do {
        _ = try await downloader.download(makeXcodeCloudArtifact(fileSize: 3), destination)
        Issue.record("Expected a redirected artifact download to fail")
    } catch let error as XcodeCloudError {
        #expect(error == .invalidArtifact("artifact download redirects are not allowed"))
        #expect(!(error.localizedDescription.contains("downloads.example")))
    }

    #expect(network.cancelCount == 1)
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(try stagingFiles(in: directory).isEmpty)
}

@Test func xcodeCloudArtifactDownloaderCancelsLyingOversizedResponseAndCleansStaging() async throws {
    let network = XcodeCloudArtifactDownloadProbe()
    let downloader = XcodeCloudArtifactDownloader.configured(
        maximumFileSize: 16,
        transport: network.transport(events: [
            .response(statusCode: 200, contentLength: 3),
            .bytes(Data([1, 2])),
            .bytes(Data([3, 4])),
        ])
    )
    let directory = try makeXcodeCloudDownloadDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("oversized.ipa")

    await #expect(throws: XcodeCloudError.invalidArtifact(
        "the artifact download exceeded Apple's metadata or the configured size limit"
    )) {
        _ = try await downloader.download(makeXcodeCloudArtifact(fileSize: 3), destination)
    }

    #expect(network.cancelCount == 1)
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(try stagingFiles(in: directory).isEmpty)
}

@Test func xcodeCloudArtifactDownloaderAtomicallyPublishesExactSecureFile() async throws {
    let bytes = Data([0x50, 0x4b, 0x03, 0x04])
    let network = XcodeCloudArtifactDownloadProbe()
    let downloader = XcodeCloudArtifactDownloader.configured(
        maximumFileSize: 16,
        transport: network.transport(events: [
            .response(statusCode: 200, contentLength: Int64(bytes.count)),
            .bytes(bytes.prefix(2)),
            .bytes(bytes.suffix(2)),
        ])
    )
    let directory = try makeXcodeCloudDownloadDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let destination = directory.appendingPathComponent("FORMA.ipa")

    let saved = try await downloader.download(
        makeXcodeCloudArtifact(fileSize: Int64(bytes.count)),
        destination
    )

    #expect(saved == destination.standardizedFileURL)
    #expect(try Data(contentsOf: destination) == bytes)
    let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
    let permissions = try #require(attributes[.posixPermissions] as? NSNumber)
    #expect(permissions.intValue & 0o777 == 0o600)
    #expect(network.cancelCount == 0)
    #expect(try stagingFiles(in: directory).isEmpty)
}

#if !os(Windows)
@Test func xcodeCloudArtifactDownloaderRejectsNonStickySharedDirectoryBeforeNetwork() async throws {
    let network = XcodeCloudArtifactDownloadProbe()
    let downloader = XcodeCloudArtifactDownloader.configured(
        maximumFileSize: 16,
        transport: network.transport(events: [])
    )
    let directory = try makeXcodeCloudDownloadDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: directory.path)

    await #expect(throws: XcodeCloudError.invalidArtifact(
        "the output directory is writable by other users without the sticky bit"
    )) {
        _ = try await downloader.download(
            makeXcodeCloudArtifact(fileSize: 3),
            directory.appendingPathComponent("artifact.ipa")
        )
    }

    #expect(network.startCount == 0)
    #expect(try stagingFiles(in: directory).isEmpty)
}

@Test func xcodeCloudArtifactDownloaderAllowsStickySharedDirectory() async throws {
    let bytes = Data([1, 2, 3])
    let network = XcodeCloudArtifactDownloadProbe()
    let downloader = XcodeCloudArtifactDownloader.configured(
        maximumFileSize: 16,
        transport: network.transport(events: [
            .response(statusCode: 200, contentLength: Int64(bytes.count)),
            .bytes(bytes),
        ])
    )
    let directory = try makeXcodeCloudDownloadDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.setAttributes([.posixPermissions: 0o1777], ofItemAtPath: directory.path)
    let destination = directory.appendingPathComponent("artifact.ipa")

    _ = try await downloader.download(
        makeXcodeCloudArtifact(fileSize: Int64(bytes.count)),
        destination
    )

    #expect(network.startCount == 1)
    #expect(try Data(contentsOf: destination) == bytes)
}

@Test func xcodeCloudArtifactDownloaderPinsResolvedParentBeforeTransfer() async throws {
    let bytes = Data([1, 2, 3])
    let root = try makeXcodeCloudDownloadDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let originalParent = root.appendingPathComponent("original", isDirectory: true)
    let replacementParent = root.appendingPathComponent("replacement", isDirectory: true)
    let linkedParent = root.appendingPathComponent("output", isDirectory: true)
    try FileManager.default.createDirectory(at: originalParent, withIntermediateDirectories: false)
    try FileManager.default.createDirectory(at: replacementParent, withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(at: linkedParent, withDestinationURL: originalParent)

    let transport = XcodeCloudArtifactDownloadTransport { _, consume in
        try FileManager.default.removeItem(at: linkedParent)
        try FileManager.default.createSymbolicLink(at: linkedParent, withDestinationURL: replacementParent)
        try consume(.response(statusCode: 200, contentLength: Int64(bytes.count)))
        try consume(.bytes(bytes))
    }
    let downloader = XcodeCloudArtifactDownloader.configured(
        maximumFileSize: 16,
        transport: transport
    )

    let saved = try await downloader.download(
        makeXcodeCloudArtifact(fileSize: Int64(bytes.count)),
        linkedParent.appendingPathComponent("artifact.ipa")
    )

    let originalArtifact = originalParent.appendingPathComponent("artifact.ipa")
    let replacementArtifact = replacementParent.appendingPathComponent("artifact.ipa")
    #expect(saved == originalArtifact.standardizedFileURL)
    #expect(try Data(contentsOf: originalArtifact) == bytes)
    #expect(!FileManager.default.fileExists(atPath: replacementArtifact.path))
}
#endif

private final class XcodeCloudArtifactDownloadProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var starts = 0
    private var cancellations = 0

    var startCount: Int {
        lock.withLock { starts }
    }

    var cancelCount: Int {
        lock.withLock { cancellations }
    }

    func transport(events: [XcodeCloudArtifactDownloadEvent]) -> XcodeCloudArtifactDownloadTransport {
        XcodeCloudArtifactDownloadTransport { [self] _, consume in
            lock.withLock { starts += 1 }
            do {
                for event in events {
                    try consume(event)
                }
            } catch {
                lock.withLock { cancellations += 1 }
                throw error
            }
        }
    }
}

private func makeXcodeCloudArtifact(fileSize: Int64?) -> XcodeCloudArtifact {
    XcodeCloudArtifact(
        id: "artifact-1",
        fileType: "ARCHIVE",
        fileName: "FORMA.ipa",
        fileSize: fileSize,
        downloadURL: URL(string: "https://downloads.example/private-artifact?secret=redacted"),
        actionID: "action-1",
        actionName: "Archive"
    )
}

private func makeXcodeCloudDownloadDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("xtool-xcode-cloud-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    return directory
}

private func stagingFiles(in directory: URL) throws -> [URL] {
    try FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: nil
    ).filter { $0.lastPathComponent.hasPrefix(".xtool-xcode-cloud-") }
}
