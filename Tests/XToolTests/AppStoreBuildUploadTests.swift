import Foundation
import Testing
@testable import XKit
@testable import XToolSupport

@Test func appStoreUploadSendsExactRangesAndCommitsSHA256() async throws {
    let recorder = UploadRecorder(statuses: [
        .init(id: "upload-1", state: .processing),
        .init(
            id: "upload-1",
            state: .complete,
            warnings: [.init(code: "W1", description: "A harmless warning")]
        ),
    ])
    let artifact = try makeTemporaryIPA(Data((0...9).map(UInt8.init)))
    defer { try? FileManager.default.removeItem(at: artifact) }

    let operations = [
        AppStoreUploadOperation(
            method: "PUT",
            url: URL(string: "https://uploads.example/first?capability=redact-me")!,
            offset: 0,
            length: 4,
            headers: [.init(name: "Content-Type", value: "application/octet-stream")],
            partNumber: 1
        ),
        AppStoreUploadOperation(
            method: "PUT",
            url: URL(string: "https://uploads.example/second?capability=redact-me")!,
            offset: 4,
            length: 6,
            headers: [.init(name: "x-upload-token", value: "opaque")],
            partNumber: 2
        ),
    ]

    let uploader = AppStoreBuildUploader(
        api: makeAPI(recorder: recorder, operations: operations),
        presignedTransport: .init { operation, body in
            await recorder.record(operation: operation, body: body)
        },
        pollingPolicy: .init(interval: .zero, timeout: .seconds(1)),
        sleep: { _ in }
    )
    let result = try await uploader.upload(ipa: artifact, info: sampleInfo)

    #expect(result.state == .complete)
    let snapshot = await recorder.snapshot()
    #expect(snapshot.sent.count == 2)
    #expect(snapshot.sent[0].operation.method == "PUT")
    #expect(snapshot.sent[0].operation.headers == [
        .init(name: "Content-Type", value: "application/octet-stream"),
    ])
    #expect(snapshot.sent[0].body == Data([0, 1, 2, 3]))
    #expect(snapshot.sent[1].operation.method == "PUT")
    #expect(snapshot.sent[1].operation.headers == [
        .init(name: "x-upload-token", value: "opaque"),
    ])
    #expect(snapshot.sent[1].body == Data([4, 5, 6, 7, 8, 9]))
    #expect(snapshot.sent.allSatisfy { sent in
        !sent.operation.headers.contains { $0.name.caseInsensitiveCompare("Authorization") == .orderedSame }
    })
    #expect(snapshot.committed == AppStoreUploadChecksums(
        sha256: "1f825aa2f0020ef7cf91dfa30da4668d791c5d4824fc8e41354b89ec05795ab3"
    ))
    #expect(snapshot.deleted.isEmpty)
    #expect(snapshot.statusRequests == 2)
}

@Test func appStoreCommitBodyUsesOnlyWholeFileSHA256() throws {
    let body = try AppStoreBuildUploadWire.commitFileJSON(
        fileID: "file-1",
        checksum: .init(sha256: "abc123")
    )
    let root = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    let data = try #require(root["data"] as? [String: Any])
    #expect(data["id"] as? String == "file-1")
    #expect(data["type"] as? String == "buildUploadFiles")
    let attributes = try #require(data["attributes"] as? [String: Any])
    #expect(attributes["uploaded"] as? Bool == true)
    let checksums = try #require(attributes["sourceFileChecksums"] as? [String: Any])
    #expect(checksums["composite"] == nil)
    #expect(Set(checksums.keys) == Set(["file"]))
    let file = try #require(checksums["file"] as? [String: Any])
    #expect(file["hash"] as? String == "abc123")
    #expect(file["algorithm"] as? String == "SHA_256")
}

@Test func appStoreWireMatchesBuildUploadCreateAndReservationShapes() throws {
    let createBody = try AppStoreBuildUploadWire.createBuildUploadJSON(
        appID: "app-1",
        info: sampleInfo
    )
    let createRoot = try #require(
        JSONSerialization.jsonObject(with: createBody) as? [String: Any]
    )
    let createData = try #require(createRoot["data"] as? [String: Any])
    let createAttributes = try #require(createData["attributes"] as? [String: Any])
    #expect(createData["type"] as? String == "buildUploads")
    #expect(createAttributes["cfBundleShortVersionString"] as? String == "1.2.3")
    #expect(createAttributes["cfBundleVersion"] as? String == "42")
    #expect(createAttributes["platform"] as? String == "IOS")
    let relationships = try #require(createData["relationships"] as? [String: Any])
    let app = try #require(relationships["app"] as? [String: Any])
    let appData = try #require(app["data"] as? [String: Any])
    #expect(appData["type"] as? String == "apps")
    #expect(appData["id"] as? String == "app-1")

    let reserveBody = try AppStoreBuildUploadWire.reserveFileJSON(
        buildUploadID: "upload-1",
        fileName: "FORMA.ipa",
        fileSize: 123
    )
    let reserveRoot = try #require(
        JSONSerialization.jsonObject(with: reserveBody) as? [String: Any]
    )
    let reserveData = try #require(reserveRoot["data"] as? [String: Any])
    let reserveAttributes = try #require(reserveData["attributes"] as? [String: Any])
    #expect(reserveData["type"] as? String == "buildUploadFiles")
    #expect(reserveAttributes["assetType"] as? String == "ASSET")
    #expect(reserveAttributes["fileName"] as? String == "FORMA.ipa")
    #expect(reserveAttributes["fileSize"] as? Int == 123)
    #expect(reserveAttributes["uti"] as? String == "com.apple.ipa")
}

@Test func appStoreWireDecodesBuildUploadAndPresignedOperations() throws {
    let uploadJSON = Data(#"""
    {
      "data": {
        "type": "buildUploads",
        "id": "upload-1",
        "attributes": {
          "state": {
            "state": "PROCESSING",
            "warnings": [{"code": "W1", "description": "warning"}]
          }
        }
      }
    }
    """#.utf8)
    let upload = try AppStoreBuildUploadWire.decodeBuildUpload(uploadJSON)
    #expect(upload.id == "upload-1")
    #expect(upload.state == .processing)
    #expect(upload.warnings == [.init(code: "W1", description: "warning")])

    let fileJSON = Data(#"""
    {
      "data": {
        "type": "buildUploadFiles",
        "id": "file-1",
        "attributes": {
          "uploadOperations": [
            {
              "method": "PUT",
              "url": "https://uploads.example/part",
              "offset": 0,
              "length": 3,
              "requestHeaders": [
                {"name": "Content-Type", "value": "application/octet-stream"}
              ],
              "partNumber": 1
            }
          ]
        }
      }
    }
    """#.utf8)
    let file = try AppStoreBuildUploadWire.decodeBuildUploadFile(fileJSON)
    #expect(file.id == "file-1")
    #expect(file.operations == [
        .init(
            method: "PUT",
            url: URL(string: "https://uploads.example/part")!,
            offset: 0,
            length: 3,
            headers: [.init(name: "Content-Type", value: "application/octet-stream")],
            partNumber: 1
        ),
    ])
}

@Test func appStoreUploadCleansReservationBeforeCommitFailure() async throws {
    let recorder = UploadRecorder(statuses: [])
    let artifact = try makeTemporaryIPA(Data([1, 2, 3]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let operations = [AppStoreUploadOperation(
        method: "PUT",
        url: URL(string: "https://uploads.example/file?capability=redact-me")!,
        offset: 0,
        length: 3,
        headers: []
    )]
    let uploader = AppStoreBuildUploader(
        api: makeAPI(recorder: recorder, operations: operations),
        presignedTransport: .init { _, _ in throw TestFailure.upload },
        sleep: { _ in }
    )

    do {
        _ = try await uploader.upload(ipa: artifact, info: sampleInfo)
        Issue.record("Expected upload to fail")
    } catch TestFailure.upload {
        // Expected.
    }

    let snapshot = await recorder.snapshot()
    #expect(snapshot.committed == nil)
    #expect(snapshot.deleted == ["upload-1"])
}

@Test func appStoreUploadDoesNotDeleteAfterCommitRequestStarts() async throws {
    let recorder = UploadRecorder(statuses: [])
    let artifact = try makeTemporaryIPA(Data([1, 2, 3]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let operation = AppStoreUploadOperation(
        method: "PUT",
        url: URL(string: "https://uploads.example/file")!,
        offset: 0,
        length: 3,
        headers: []
    )
    let api = AppStoreBuildUploadAPI(
        findApp: { bundleIdentifier in
            .init(id: "app-1", bundleIdentifier: bundleIdentifier)
        },
        createBuildUpload: { _, _ in .init(id: "upload-1", state: .awaitingUpload) },
        reserveFile: { _, _, _ in .init(id: "file-1", operations: [operation]) },
        commitFile: { _, checksum in
            await recorder.commit(checksum)
            throw TestFailure.upload
        },
        getBuildUpload: { _ in .init(id: "upload-1", state: .complete) },
        deleteBuildUpload: { id in await recorder.delete(id) }
    )
    let uploader = AppStoreBuildUploader(
        api: api,
        presignedTransport: .init { operation, body in
            await recorder.record(operation: operation, body: body)
        },
        sleep: { _ in }
    )

    do {
        _ = try await uploader.upload(ipa: artifact, info: sampleInfo)
        Issue.record("Expected commit request to fail")
    } catch TestFailure.upload {
        // Expected.
    }

    let snapshot = await recorder.snapshot()
    #expect(snapshot.committed != nil)
    #expect(snapshot.deleted.isEmpty)
}

@Test func appStoreUploadPreservesCommittedFailureAndSanitizesDetails() async throws {
    let recorder = UploadRecorder(statuses: [
        .init(
            id: "upload-1",
            state: .failed,
            errors: [.init(
                code: "FAILED",
                description: "See https://uploads.example/file?capability=redact-me Bearer xxx"
            )]
        ),
    ])
    let artifact = try makeTemporaryIPA(Data([1, 2, 3]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let operations = [AppStoreUploadOperation(
        method: "PUT",
        url: URL(string: "https://uploads.example/file?capability=redact-me")!,
        offset: 0,
        length: 3,
        headers: []
    )]
    let uploader = AppStoreBuildUploader(
        api: makeAPI(recorder: recorder, operations: operations),
        presignedTransport: .init { operation, body in
            await recorder.record(operation: operation, body: body)
        },
        pollingPolicy: .init(interval: .zero, timeout: .seconds(1)),
        sleep: { _ in }
    )

    do {
        _ = try await uploader.upload(ipa: artifact, info: sampleInfo)
        Issue.record("Expected processing to fail")
    } catch let error as AppStoreUploadError {
        let message = try #require(error.errorDescription)
        #expect(!message.contains("capability=redact-me"))
        #expect(!message.contains("Bearer xxx"))
        #expect(message.contains("<redacted-url>"))
        #expect(message.contains("Bearer <redacted>"))
    }

    let snapshot = await recorder.snapshot()
    #expect(snapshot.committed != nil)
    #expect(snapshot.deleted.isEmpty)
}

@Test func appStoreUploadRejectsIncompleteRangesBeforeSending() async throws {
    let recorder = UploadRecorder(statuses: [])
    let artifact = try makeTemporaryIPA(Data([1, 2, 3]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let operations = [AppStoreUploadOperation(
        method: "PUT",
        url: URL(string: "https://uploads.example/file")!,
        offset: 1,
        length: 2,
        headers: []
    )]
    let uploader = AppStoreBuildUploader(
        api: makeAPI(recorder: recorder, operations: operations),
        presignedTransport: .init { operation, body in
            await recorder.record(operation: operation, body: body)
        },
        sleep: { _ in }
    )

    do {
        _ = try await uploader.upload(ipa: artifact, info: sampleInfo)
        Issue.record("Expected range validation to fail")
    } catch let error as AppStoreUploadError {
        guard case .invalidOperations = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
    }

    let snapshot = await recorder.snapshot()
    #expect(snapshot.sent.isEmpty)
    #expect(snapshot.deleted == ["upload-1"])
}

@Test func appStoreUploadRejectsUnsafeOperations() throws {
    let url = URL(string: "https://uploads.example/file")!
    let unsafe = [
        AppStoreUploadOperation(
            method: "POST",
            url: url,
            offset: 0,
            length: 3,
            headers: []
        ),
        AppStoreUploadOperation(
            method: "PUT",
            url: url,
            offset: 0,
            length: 3,
            headers: [],
            partNumber: 0
        ),
        AppStoreUploadOperation(
            method: "PUT",
            url: url,
            offset: 0,
            length: 3,
            headers: [.init(name: "x-safe", value: "value\r\ninjected: true")]
        ),
    ]

    for operation in unsafe {
        do {
            try AppStoreBuildUploader.validate(operations: [operation], fileSize: 3)
            Issue.record("Expected unsafe upload operation to fail validation")
        } catch let error as AppStoreUploadError {
            guard case .invalidOperations = error else {
                Issue.record("Unexpected error: \(error)")
                continue
            }
        }
    }
}

@Test func ipaMetadataReaderReadsOneTopLevelApplicationAndCleansUp() async throws {
    let artifact = try makeTemporaryIPA(Data([0]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let destinations = DestinationRecorder()
    let reader = IPAMetadataReader { _, destination in
        await destinations.record(destination)
        let app = destination.appendingPathComponent("Payload/FORMA.app", isDirectory: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "com.example.forma",
            "CFBundleShortVersionString": "1.2.3",
            "CFBundleVersion": "42",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .binary,
            options: 0
        )
        try data.write(to: app.appendingPathComponent("Info.plist"))
    }

    let info = try await reader.read(artifact)
    #expect(info == sampleInfo)
    let destination = await destinations.value()
    let extracted = try #require(destination)
    #expect(!FileManager.default.fileExists(atPath: extracted.path))
}

@Test func appStoreCommandPreflightRunsBeforeMetadataOrReservation() async throws {
    let artifact = try makeTemporaryIPA(Data([0]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let order = PreflightOrderRecorder()
    let operation = AppStoreUploadWorkflow(
        uploader: AppStoreBuildUploader(
            api: AppStoreBuildUploadAPI(
                findApp: { bundleIdentifier in
                    await order.recordReservation()
                    return .init(id: "app-1", bundleIdentifier: bundleIdentifier)
                },
                createBuildUpload: { _, _ in .init(id: "upload-1", state: .awaitingUpload) },
                reserveFile: { _, _, _ in .init(id: "file-1", operations: []) },
                commitFile: { _, _ in },
                getBuildUpload: { _ in .init(id: "upload-1", state: .complete) },
                deleteBuildUpload: { _ in }
            ),
            presignedTransport: .init { _, _ in }
        )
    )

    do {
        _ = try await operation.upload(
            ipa: artifact,
            preflight: { _ in
                await order.recordPreflight()
                throw TestFailure.upload
            }
        )
        Issue.record("Expected preflight to fail")
    } catch TestFailure.upload {
        // Expected.
    }

    let snapshot = await order.snapshot()
    #expect(snapshot.preflight)
    #expect(!snapshot.reservation)
}

private let sampleInfo = AppStoreIPAInfo(
    bundleIdentifier: "com.example.forma",
    shortVersion: "1.2.3",
    buildVersion: "42",
    platform: .iOS
)

private enum TestFailure: Error, Sendable {
    case upload
}

private actor DestinationRecorder {
    private var destination: URL?

    func record(_ value: URL) {
        destination = value
    }

    func value() -> URL? {
        destination
    }
}

private actor PreflightOrderRecorder {
    private var didRunPreflight = false
    private var didReserve = false

    func recordPreflight() { didRunPreflight = true }
    func recordReservation() { didReserve = true }

    func snapshot() -> (preflight: Bool, reservation: Bool) {
        (didRunPreflight, didReserve)
    }
}

private actor UploadRecorder {
    struct Sent: Sendable {
        var operation: AppStoreUploadOperation
        var body: Data
    }

    struct Snapshot: Sendable {
        var sent: [Sent]
        var committed: AppStoreUploadChecksums?
        var deleted: [String]
        var statusRequests: Int
    }

    private var sent: [Sent] = []
    private var committed: AppStoreUploadChecksums?
    private var deleted: [String] = []
    private var statuses: [AppStoreBuildUploadRecord]
    private var statusRequests = 0

    init(statuses: [AppStoreBuildUploadRecord]) {
        self.statuses = statuses
    }

    func record(operation: AppStoreUploadOperation, body: Data) {
        sent.append(.init(operation: operation, body: body))
    }

    func commit(_ value: AppStoreUploadChecksums) {
        committed = value
    }

    func delete(_ id: String) {
        deleted.append(id)
    }

    func nextStatus() throws -> AppStoreBuildUploadRecord {
        statusRequests += 1
        guard !statuses.isEmpty else { throw TestFailure.upload }
        return statuses.removeFirst()
    }

    func snapshot() -> Snapshot {
        .init(
            sent: sent,
            committed: committed,
            deleted: deleted,
            statusRequests: statusRequests
        )
    }
}

private func makeAPI(
    recorder: UploadRecorder,
    operations: [AppStoreUploadOperation]
) -> AppStoreBuildUploadAPI {
    AppStoreBuildUploadAPI(
        findApp: { bundleIdentifier in
            .init(id: "app-1", bundleIdentifier: bundleIdentifier, name: "FORMA")
        },
        createBuildUpload: { _, _ in
            .init(id: "upload-1", state: .awaitingUpload)
        },
        reserveFile: { _, _, _ in
            .init(id: "file-1", operations: operations)
        },
        commitFile: { _, checksum in
            await recorder.commit(checksum)
        },
        getBuildUpload: { _ in
            try await recorder.nextStatus()
        },
        deleteBuildUpload: { id in
            await recorder.delete(id)
        }
    )
}

private func makeTemporaryIPA(_ data: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("xtool-test-\(UUID().uuidString).ipa")
    try data.write(to: url, options: .atomic)
    return url
}
