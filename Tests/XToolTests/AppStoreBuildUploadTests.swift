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
        presignedTransport: .init { operation, source in
            let body = try Data(contentsOf: source.fileURL)
            await recorder.record(operation: operation, source: source, body: body)
        },
        pollingPolicy: .init(interval: .zero, timeout: .seconds(1)),
        sleep: { _ in }
    )
    let progress = UploadProgressRecorder()
    let result = try await uploader.upload(
        ipa: artifact,
        info: sampleInfo,
        progress: { progress.record($0) }
    )

    #expect(result.state == .complete)
    let snapshot = await recorder.snapshot()
    #expect(snapshot.sent.count == 2)
    #expect(snapshot.sent[0].operation.method == "PUT")
    #expect(snapshot.sent[0].operation.headers == [
        .init(name: "Content-Type", value: "application/octet-stream"),
    ])
    #expect(snapshot.sent[0].body == Data([0, 1, 2, 3]))
    #expect(snapshot.sent[0].source.length == 4)
    #expect(snapshot.sent[0].source.fileURL != artifact)
    #expect(snapshot.sent[1].operation.method == "PUT")
    #expect(snapshot.sent[1].operation.headers == [
        .init(name: "x-upload-token", value: "opaque"),
    ])
    #expect(snapshot.sent[1].body == Data([4, 5, 6, 7, 8, 9]))
    #expect(snapshot.sent[1].source.length == 6)
    #expect(snapshot.sent[1].source.fileURL != artifact)
    #expect(snapshot.sent.allSatisfy {
        !FileManager.default.fileExists(atPath: $0.source.fileURL.path)
    })
    #expect(snapshot.sent.allSatisfy { sent in
        !sent.operation.headers.contains { $0.name.caseInsensitiveCompare("Authorization") == .orderedSame }
    })
    #expect(snapshot.committed == AppStoreUploadChecksums(
        sha256: "1f825aa2f0020ef7cf91dfa30da4668d791c5d4824fc8e41354b89ec05795ab3"
    ))
    #expect(snapshot.deleted.isEmpty)
    #expect(snapshot.statusRequests == 2)
    #expect(progress.snapshot().contains(.reserved(uploadID: "upload-1")))
}

@Test func appStoreUploadBuildsLargeRangesAsBoundedFileBackedSources() throws {
    let size = AppStoreBuildUploader.uploadCopyBufferSize * 2 + 31
    let artifact = try makeTemporaryIPA(Data(repeating: 0xAB, count: size))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let operation = AppStoreUploadOperation(
        method: "PUT",
        url: URL(string: "https://uploads.example/part")!,
        offset: 1,
        length: Int64(size - 2),
        headers: []
    )

    let prepared = try AppStoreBuildUploader.prepareUploadSource(
        artifact,
        operation: operation,
        fileSize: Int64(size)
    )
    defer { prepared.removeTemporaryFile() }

    #expect(prepared.uploadSource.fileURL != artifact)
    #expect(prepared.uploadSource.length > Int64(AppStoreBuildUploader.uploadCopyBufferSize))
    let values = try prepared.uploadSource.fileURL.resourceValues(forKeys: [.fileSizeKey])
    #expect(values.fileSize == size - 2)
    #if !os(Windows)
    let attributes = try FileManager.default.attributesOfItem(
        atPath: prepared.uploadSource.fileURL.path
    )
    let permissions = try #require(attributes[.posixPermissions] as? NSNumber)
    #expect(permissions.intValue & 0o777 == 0o600)
    #endif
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

@Test func appStoreUploadCleansMultipartTemporaryFileWhenTransportThrows() async throws {
    let recorder = UploadRecorder(statuses: [])
    let artifact = try makeTemporaryIPA(Data([1, 2, 3, 4]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let operations = [
        AppStoreUploadOperation(
            method: "PUT",
            url: URL(string: "https://uploads.example/first")!,
            offset: 0,
            length: 2,
            headers: [],
            partNumber: 1
        ),
        AppStoreUploadOperation(
            method: "PUT",
            url: URL(string: "https://uploads.example/second")!,
            offset: 2,
            length: 2,
            headers: [],
            partNumber: 2
        ),
    ]
    let uploader = AppStoreBuildUploader(
        api: makeAPI(recorder: recorder, operations: operations),
        presignedTransport: .init { operation, source in
            await recorder.record(operation: operation, source: source, body: Data())
            throw TestFailure.upload
        },
        sleep: { _ in }
    )

    do {
        _ = try await uploader.upload(ipa: artifact, info: sampleInfo)
        Issue.record("Expected multipart transfer to fail")
    } catch TestFailure.upload {
        // Expected.
    }

    let snapshot = await recorder.snapshot()
    #expect(snapshot.sent.count == 1)
    let temporarySource = try #require(snapshot.sent.first?.source.fileURL)
    #expect(temporarySource != artifact)
    #expect(!FileManager.default.fileExists(atPath: temporarySource.path))
    #expect(snapshot.deleted == ["upload-1"])
}

@Test func appStoreUploadReconcilesALostCommitResponse() async throws {
    let recorder = UploadRecorder(statuses: [
        .init(id: "upload-1", state: .complete),
    ])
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
            throw AppStoreUploadError.api(status: 0, details: ["Network request failed"])
        },
        getBuildUpload: { _ in try await recorder.nextStatus() },
        deleteBuildUpload: { id in await recorder.delete(id) }
    )
    let uploader = AppStoreBuildUploader(
        api: api,
        presignedTransport: .init { operation, source in
            let body = try Data(contentsOf: source.fileURL)
            await recorder.record(operation: operation, source: source, body: body)
        },
        sleep: { _ in }
    )

    let result = try await uploader.upload(ipa: artifact, info: sampleInfo)

    let snapshot = await recorder.snapshot()
    #expect(result.state == .complete)
    #expect(snapshot.committed != nil)
    #expect(snapshot.deleted.isEmpty)
    #expect(snapshot.statusRequests == 1)
}

@Test func appStoreUploadRetriesTransientPollingFailures() async throws {
    let recorder = UploadRecorder(
        statuses: [.init(id: "upload-1", state: .complete)],
        transientStatusFailures: 2
    )
    let artifact = try makeTemporaryIPA(Data([1, 2, 3]))
    defer { try? FileManager.default.removeItem(at: artifact) }
    let operations = [AppStoreUploadOperation(
        method: "PUT",
        url: URL(string: "https://uploads.example/file")!,
        offset: 0,
        length: 3,
        headers: []
    )]
    let uploader = AppStoreBuildUploader(
        api: makeAPI(recorder: recorder, operations: operations),
        presignedTransport: .init { _, _ in },
        pollingPolicy: .init(interval: .zero, timeout: .seconds(1)),
        sleep: { _ in }
    )

    let result = try await uploader.upload(ipa: artifact, info: sampleInfo)

    #expect(result.state == .complete)
    let snapshot = await recorder.snapshot()
    #expect(snapshot.statusRequests == 3)
    #expect(snapshot.deleted.isEmpty)
}

@Test func appStoreUploadFailsActionablyWhenAwaitingUploadPersists() async throws {
    let recorder = UploadRecorder(statuses: [
        .init(id: "upload-stalled", state: .awaitingUpload),
        .init(id: "upload-stalled", state: .awaitingUpload),
        .init(id: "upload-stalled", state: .awaitingUpload),
    ])
    let uploader = AppStoreBuildUploader(
        api: makeAPI(recorder: recorder, operations: []),
        presignedTransport: .init { _, _ in },
        pollingPolicy: .init(
            interval: .zero,
            timeout: .seconds(1),
            awaitingUploadGraceObservations: 3
        ),
        sleep: { _ in }
    )

    do {
        _ = try await uploader.resume(uploadID: "upload-stalled")
        Issue.record("Expected persistent AWAITING_UPLOAD to fail")
    } catch let error as AppStoreUploadError {
        guard case .awaitingUploadStalled(let uploadID, let observations) = error else {
            Issue.record("Unexpected error: \(error)")
            return
        }
        #expect(uploadID == "upload-stalled")
        #expect(observations == 3)
        let message = try #require(error.errorDescription)
        #expect(message.contains("xtool app-store status upload-stalled"))
        #expect(message.contains("xtool app-store cancel upload-stalled"))
    }

    let snapshot = await recorder.snapshot()
    #expect(snapshot.statusRequests == 3)
    #expect(snapshot.deleted.isEmpty)
}

@Test func appStoreCancelDeletesOnlyAwaitingUploadReservations() async throws {
    let awaitingRecorder = UploadRecorder(statuses: [
        .init(id: "upload-awaiting", state: .awaitingUpload),
    ])
    let awaitingUploader = AppStoreBuildUploader(
        api: makeAPI(recorder: awaitingRecorder, operations: []),
        presignedTransport: .init { _, _ in }
    )

    let result = try await awaitingUploader.cancel(uploadID: "upload-awaiting")

    #expect(result == .cancelled)
    let awaitingSnapshot = await awaitingRecorder.snapshot()
    #expect(awaitingSnapshot.deleted == ["upload-awaiting"])

    let protectedStates: [AppStoreBuildUploadRecord.State] = [
        .processing,
        .complete,
        .failed,
        .unknown("FUTURE_STATE"),
    ]
    for state in protectedStates {
        let recorder = UploadRecorder(statuses: [.init(id: "upload-protected", state: state)])
        let uploader = AppStoreBuildUploader(
            api: makeAPI(recorder: recorder, operations: []),
            presignedTransport: .init { _, _ in }
        )

        do {
            _ = try await uploader.cancel(uploadID: "upload-protected")
            Issue.record("Expected cancellation to be rejected for \(state)")
        } catch let error as AppStoreUploadError {
            guard case .cancellationNotAllowed(let uploadID, let observedState) = error else {
                Issue.record("Unexpected error: \(error)")
                continue
            }
            #expect(uploadID == "upload-protected")
            #expect(observedState == state)
        }
        let snapshot = await recorder.snapshot()
        #expect(snapshot.deleted.isEmpty)
    }
}

@Test func appStoreCancelTreatsDeleteNotFoundAsAlreadyGone() async throws {
    let api = AppStoreBuildUploadAPI(
        findApp: { _ in throw TestFailure.upload },
        createBuildUpload: { _, _ in throw TestFailure.upload },
        reserveFile: { _, _, _ in throw TestFailure.upload },
        commitFile: { _, _ in throw TestFailure.upload },
        getBuildUpload: { id in .init(id: id, state: .awaitingUpload) },
        deleteBuildUpload: { _ in
            throw AppStoreUploadError.api(status: 404, details: ["Not found"])
        }
    )
    let uploader = AppStoreBuildUploader(
        api: api,
        presignedTransport: .init { _, _ in }
    )

    let result = try await uploader.cancel(uploadID: "upload-gone")

    #expect(result == .alreadyGone)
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
        presignedTransport: .init { operation, source in
            let body = try Data(contentsOf: source.fileURL)
            await recorder.record(operation: operation, source: source, body: body)
        },
        pollingPolicy: .init(interval: .zero, timeout: .seconds(1)),
        sleep: { _ in }
    )

    do {
        _ = try await uploader.upload(ipa: artifact, info: sampleInfo)
        Issue.record("Expected processing to fail")
    } catch let error as AppStoreUploadError {
        let message = try #require(error.errorDescription)
        let reflected = String(reflecting: error)
        #expect(!message.contains("capability=redact-me"))
        #expect(!message.contains("Bearer xxx"))
        #expect(message.contains("<redacted-url>"))
        #expect(message.contains("Bearer <redacted>"))
        #expect(!reflected.contains("capability=redact-me"))
        #expect(!reflected.contains("Bearer xxx"))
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
        presignedTransport: .init { operation, source in
            let body = try Data(contentsOf: source.fileURL)
            await recorder.record(operation: operation, source: source, body: body)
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

private final class UploadProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [AppStoreUploadProgress] = []

    func record(_ value: AppStoreUploadProgress) {
        lock.withLock { values.append(value) }
    }

    func snapshot() -> [AppStoreUploadProgress] {
        lock.withLock { values }
    }
}

private actor UploadRecorder {
    struct Sent: Sendable {
        var operation: AppStoreUploadOperation
        var source: AppStoreUploadSource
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
    private var transientStatusFailures: Int
    private var statusRequests = 0

    init(statuses: [AppStoreBuildUploadRecord], transientStatusFailures: Int = 0) {
        self.statuses = statuses
        self.transientStatusFailures = transientStatusFailures
    }

    func record(
        operation: AppStoreUploadOperation,
        source: AppStoreUploadSource,
        body: Data
    ) {
        sent.append(.init(operation: operation, source: source, body: body))
    }

    func commit(_ value: AppStoreUploadChecksums) {
        committed = value
    }

    func delete(_ id: String) {
        deleted.append(id)
    }

    func nextStatus() throws -> AppStoreBuildUploadRecord {
        statusRequests += 1
        if transientStatusFailures > 0 {
            transientStatusFailures -= 1
            throw AppStoreUploadError.api(status: 503, details: ["Temporarily unavailable"])
        }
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
