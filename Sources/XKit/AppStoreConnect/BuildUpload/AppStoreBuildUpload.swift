import Foundation
import Crypto

public struct AppStoreIPAInfo: Sendable, Equatable {
    public enum Platform: String, Sendable {
        case iOS = "IOS"
        case tvOS = "TV_OS"
        case visionOS = "VISION_OS"
    }

    public var bundleIdentifier: String
    public var shortVersion: String
    public var buildVersion: String
    public var platform: Platform

    public init(
        bundleIdentifier: String,
        shortVersion: String,
        buildVersion: String,
        platform: Platform
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.platform = platform
    }
}

public struct AppStoreAppRecord: Sendable, Equatable {
    public var id: String
    public var bundleIdentifier: String
    public var name: String?

    public init(id: String, bundleIdentifier: String, name: String? = nil) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }
}

public struct AppStoreUploadHeader: Sendable, Equatable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct AppStoreUploadOperation: Sendable, Equatable {
    public var method: String
    public var url: URL
    public var offset: Int64
    public var length: Int64
    public var headers: [AppStoreUploadHeader]
    public var partNumber: Int64?

    public init(
        method: String,
        url: URL,
        offset: Int64,
        length: Int64,
        headers: [AppStoreUploadHeader],
        partNumber: Int64? = nil
    ) {
        self.method = method
        self.url = url
        self.offset = offset
        self.length = length
        self.headers = headers
        self.partNumber = partNumber
    }
}

public struct AppStoreBuildUploadFile: Sendable, Equatable {
    public var id: String
    public var operations: [AppStoreUploadOperation]

    public init(id: String, operations: [AppStoreUploadOperation]) {
        self.id = id
        self.operations = operations
    }
}

public struct AppStoreUploadChecksums: Sendable, Equatable {
    public var sha256: String

    public init(sha256: String) {
        self.sha256 = sha256
    }
}

public struct AppStoreUploadStateDetail: Sendable, Equatable {
    public var code: String?
    public var description: String?

    public init(code: String? = nil, description: String? = nil) {
        self.code = code
        self.description = description
    }
}

public struct AppStoreBuildUploadRecord: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case awaitingUpload
        case processing
        case failed
        case complete
        case unknown(String)
    }

    public var id: String
    public var state: State
    public var errors: [AppStoreUploadStateDetail]
    public var warnings: [AppStoreUploadStateDetail]
    public var infos: [AppStoreUploadStateDetail]

    public init(
        id: String,
        state: State,
        errors: [AppStoreUploadStateDetail] = [],
        warnings: [AppStoreUploadStateDetail] = [],
        infos: [AppStoreUploadStateDetail] = []
    ) {
        self.id = id
        self.state = state
        self.errors = errors
        self.warnings = warnings
        self.infos = infos
    }
}

public struct AppStoreBuildUploadAPI: Sendable {
    public var findApp: @Sendable (_ bundleIdentifier: String) async throws -> AppStoreAppRecord
    public var createBuildUpload: @Sendable (
        _ appID: String,
        _ info: AppStoreIPAInfo
    ) async throws -> AppStoreBuildUploadRecord
    public var reserveFile: @Sendable (
        _ buildUploadID: String,
        _ fileName: String,
        _ fileSize: Int64
    ) async throws -> AppStoreBuildUploadFile
    public var commitFile: @Sendable (
        _ fileID: String,
        _ checksums: AppStoreUploadChecksums
    ) async throws -> Void
    public var getBuildUpload: @Sendable (_ id: String) async throws -> AppStoreBuildUploadRecord
    public var deleteBuildUpload: @Sendable (_ id: String) async throws -> Void

    public init(
        findApp: @Sendable @escaping (String) async throws -> AppStoreAppRecord,
        createBuildUpload: @Sendable @escaping (
            String,
            AppStoreIPAInfo
        ) async throws -> AppStoreBuildUploadRecord,
        reserveFile: @Sendable @escaping (String, String, Int64) async throws -> AppStoreBuildUploadFile,
        commitFile: @Sendable @escaping (String, AppStoreUploadChecksums) async throws -> Void,
        getBuildUpload: @Sendable @escaping (String) async throws -> AppStoreBuildUploadRecord,
        deleteBuildUpload: @Sendable @escaping (String) async throws -> Void
    ) {
        self.findApp = findApp
        self.createBuildUpload = createBuildUpload
        self.reserveFile = reserveFile
        self.commitFile = commitFile
        self.getBuildUpload = getBuildUpload
        self.deleteBuildUpload = deleteBuildUpload
    }
}

public struct AppStoreUploadSource: Sendable, Equatable {
    public var fileURL: URL
    public var length: Int64

    public init(fileURL: URL, length: Int64) {
        self.fileURL = fileURL
        self.length = length
    }
}

public struct AppStorePresignedTransport: Sendable {
    public var send: @Sendable (
        _ operation: AppStoreUploadOperation,
        _ source: AppStoreUploadSource
    ) async throws -> Void

    public init(
        send: @Sendable @escaping (
            AppStoreUploadOperation,
            AppStoreUploadSource
        ) async throws -> Void
    ) {
        self.send = send
    }
}

public struct AppStoreUploadPollingPolicy: Sendable {
    public var interval: Duration
    public var timeout: Duration
    public var awaitingUploadGraceObservations: Int

    public init(
        interval: Duration = .seconds(15),
        timeout: Duration = .seconds(30 * 60),
        awaitingUploadGraceObservations: Int = 3
    ) {
        self.interval = interval
        self.timeout = timeout
        self.awaitingUploadGraceObservations = max(1, awaitingUploadGraceObservations)
    }
}

public enum AppStoreUploadProgress: Sendable, Equatable {
    case reserving
    case reserved(uploadID: String)
    case uploading(part: Int, count: Int)
    case committing
    case processing
    case complete(warnings: [AppStoreUploadStateDetail])
}

public enum AppStoreUploadCancellationResult: Sendable, Equatable {
    case cancelled
    case alreadyGone
}

public enum AppStoreUploadError: Error, LocalizedError, Equatable {
    case invalidArtifact(String)
    case invalidOperations(String)
    case appNotFound(String)
    case duplicateApps(String)
    case api(status: Int, details: [String])
    case partTransportFailed
    case partUploadFailed(status: Int)
    case processingFailed(uploadID: String, details: [AppStoreUploadStateDetail])
    case processingTimedOut(uploadID: String)
    case awaitingUploadStalled(uploadID: String, observations: Int)
    case cancellationNotAllowed(uploadID: String, state: AppStoreBuildUploadRecord.State)

    public var errorDescription: String? {
        switch self {
        case .invalidArtifact(let reason):
            "Invalid IPA: \(reason)"
        case .invalidOperations(let reason):
            "Apple returned invalid upload operations: \(reason)"
        case .appNotFound(let bundleIdentifier):
            "No App Store Connect app exactly matches bundle ID '\(bundleIdentifier)'."
        case .duplicateApps(let bundleIdentifier):
            "More than one App Store Connect app matched bundle ID '\(bundleIdentifier)'."
        case .api(let status, let details):
            "App Store Connect API request failed (HTTP \(status))\(Self.detailSuffix(details))."
        case .partTransportFailed:
            "A presigned build upload operation failed because of a network error."
        case .partUploadFailed(let status):
            "A presigned build upload operation failed (HTTP \(status))."
        case .processingFailed(let uploadID, let details):
            "Apple rejected build upload \(uploadID)\(Self.detailSuffix(details.compactMap(Self.format)))."
        case .processingTimedOut(let uploadID):
            "Build upload \(uploadID) is still processing after the configured timeout."
        case .awaitingUploadStalled(let uploadID, let observations):
            "Build upload \(uploadID) remained AWAITING_UPLOAD after \(observations) checks. "
                + "Its file commit was not confirmed; inspect it with "
                + "`xtool app-store status \(uploadID)` or release it with "
                + "`xtool app-store cancel \(uploadID)`."
        case .cancellationNotAllowed(let uploadID, let state):
            "Build upload \(uploadID) cannot be cancelled while its state is "
                + "\(Self.describe(state)). Only AWAITING_UPLOAD reservations can be cancelled."
        }
    }

    private static func describe(_ state: AppStoreBuildUploadRecord.State) -> String {
        switch state {
        case .awaitingUpload: "AWAITING_UPLOAD"
        case .processing: "PROCESSING"
        case .failed: "FAILED"
        case .complete: "COMPLETE"
        case .unknown(let value): "UNKNOWN (\(sanitize(value)))"
        }
    }

    private static func format(_ detail: AppStoreUploadStateDetail) -> String? {
        let value = [detail.code, detail.description]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ": ")
        return value.isEmpty ? nil : sanitize(value)
    }

    public static func sanitize(_ value: String) -> String {
        var result = value.replacingOccurrences(
            of: #"(?i)https?://\S+"#,
            with: "<redacted-url>",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: #"(?i)bearer\s+[A-Za-z0-9._~+\-/]+=*"#,
            with: "Bearer <redacted>",
            options: .regularExpression
        )
        return String(result.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
    }

    private static func detailSuffix(_ details: [String]) -> String {
        let safe = details.map(sanitize).filter { !$0.isEmpty }
        return safe.isEmpty ? "" : ": \(safe.joined(separator: "; "))"
    }
}

public struct AppStoreBuildUploader: Sendable {
    public var api: AppStoreBuildUploadAPI
    public var presignedTransport: AppStorePresignedTransport
    public var pollingPolicy: AppStoreUploadPollingPolicy
    public var sleep: @Sendable (Duration) async throws -> Void

    public init(
        api: AppStoreBuildUploadAPI,
        presignedTransport: AppStorePresignedTransport,
        pollingPolicy: AppStoreUploadPollingPolicy = .init(),
        sleep: @Sendable @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.api = api
        self.presignedTransport = presignedTransport
        self.pollingPolicy = pollingPolicy
        self.sleep = sleep
    }

    @discardableResult
    public func upload(
        ipa: URL,
        info: AppStoreIPAInfo,
        progress: @Sendable (AppStoreUploadProgress) -> Void = { _ in }
    ) async throws -> AppStoreBuildUploadRecord {
        let fileSize = try Self.fileSize(of: ipa)
        progress(.reserving)

        let app = try await api.findApp(info.bundleIdentifier)
        guard app.bundleIdentifier == info.bundleIdentifier else {
            throw AppStoreUploadError.appNotFound(info.bundleIdentifier)
        }

        let upload = try await api.createBuildUpload(app.id, info)
        progress(.reserved(uploadID: upload.id))
        var commitStarted = false

        do {
            let reservation = try await api.reserveFile(upload.id, ipa.lastPathComponent, fileSize)
            try Self.validate(operations: reservation.operations, fileSize: fileSize)

            let checksums = try Self.checksums(of: ipa)
            for (index, operation) in reservation.operations.enumerated() {
                try Task.checkCancellation()
                progress(.uploading(part: index + 1, count: reservation.operations.count))
                let source = try Self.prepareUploadSource(
                    ipa,
                    operation: operation,
                    fileSize: fileSize
                )
                defer { source.removeTemporaryFile() }
                try await presignedTransport.send(operation, source.uploadSource)
            }

            progress(.committing)
            // The PATCH may have reached Apple even if its response is lost. From
            // this point onward deletion is unsafe because it can race a valid commit.
            commitStarted = true
            do {
                try await api.commitFile(reservation.id, checksums)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // The PATCH may have succeeded even when its response was lost.
                // Reconcile through the build upload instead of deleting or
                // repeating the complete upload.
                guard Self.isTransient(error) else { throw error }
            }

            progress(.processing)
            return try await poll(uploadID: upload.id, progress: progress)
        } catch {
            if !commitStarted {
                try? await api.deleteBuildUpload(upload.id)
            }
            throw error
        }
    }

    @discardableResult
    public func resume(
        uploadID: String,
        progress: @Sendable (AppStoreUploadProgress) -> Void = { _ in }
    ) async throws -> AppStoreBuildUploadRecord {
        progress(.processing)
        return try await poll(uploadID: uploadID, progress: progress)
    }

    @discardableResult
    public func cancel(uploadID: String) async throws -> AppStoreUploadCancellationResult {
        let status: AppStoreBuildUploadRecord
        do {
            status = try await api.getBuildUpload(uploadID)
        } catch {
            if Self.isNotFound(error) { return .alreadyGone }
            throw error
        }

        guard status.state == .awaitingUpload else {
            throw AppStoreUploadError.cancellationNotAllowed(
                uploadID: uploadID,
                state: status.state
            )
        }

        do {
            try await api.deleteBuildUpload(uploadID)
            return .cancelled
        } catch {
            if Self.isNotFound(error) { return .alreadyGone }
            throw error
        }
    }

    private func poll(
        uploadID: String,
        progress: @Sendable (AppStoreUploadProgress) -> Void
    ) async throws -> AppStoreBuildUploadRecord {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: pollingPolicy.timeout)
        var consecutiveAwaitingUploadObservations = 0

        while clock.now < deadline {
            try Task.checkCancellation()
            let status: AppStoreBuildUploadRecord
            do {
                status = try await api.getBuildUpload(uploadID)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard Self.isTransient(error) else { throw error }
                try await waitForNextPoll(clock: clock, deadline: deadline)
                continue
            }
            switch status.state {
            case .complete:
                progress(.complete(warnings: status.warnings))
                return status
            case .failed:
                let safeDetails = status.errors.map {
                    AppStoreUploadStateDetail(
                        code: $0.code.map(AppStoreUploadError.sanitize),
                        description: $0.description.map(AppStoreUploadError.sanitize)
                    )
                }
                throw AppStoreUploadError.processingFailed(uploadID: uploadID, details: safeDetails)
            case .awaitingUpload:
                consecutiveAwaitingUploadObservations += 1
                guard consecutiveAwaitingUploadObservations
                    < pollingPolicy.awaitingUploadGraceObservations
                else {
                    throw AppStoreUploadError.awaitingUploadStalled(
                        uploadID: uploadID,
                        observations: consecutiveAwaitingUploadObservations
                    )
                }
                try await waitForNextPoll(clock: clock, deadline: deadline)
            case .processing, .unknown:
                consecutiveAwaitingUploadObservations = 0
                try await waitForNextPoll(clock: clock, deadline: deadline)
            }
        }

        throw AppStoreUploadError.processingTimedOut(uploadID: uploadID)
    }

    private func waitForNextPoll(
        clock: ContinuousClock,
        deadline: ContinuousClock.Instant
    ) async throws {
        let remaining = clock.now.duration(to: deadline)
        guard remaining > .zero else { return }
        try await sleep(min(pollingPolicy.interval, remaining))
    }

    private static func isTransient(_ error: Error) -> Bool {
        if let error = error as? AppStoreUploadError,
           case .api(let status, _) = error {
            return status == 0
                || status == 408
                || status == 425
                || status == 429
                || (500..<600).contains(status)
        }
        return error is URLError
    }

    private static func isNotFound(_ error: Error) -> Bool {
        guard let error = error as? AppStoreUploadError,
              case .api(let status, _) = error
        else { return false }
        return status == 404
    }

    private static func fileSize(of url: URL) throws -> Int64 {
        guard url.pathExtension.lowercased() == "ipa" else {
            throw AppStoreUploadError.invalidArtifact("the file extension must be .ipa")
        }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw AppStoreUploadError.invalidArtifact("the file is missing or empty")
        }
        return Int64(size)
    }

    static func validate(operations: [AppStoreUploadOperation], fileSize: Int64) throws {
        guard !operations.isEmpty else {
            throw AppStoreUploadError.invalidOperations("no upload operations were supplied")
        }

        let sorted = operations.sorted { $0.offset < $1.offset }
        var nextOffset: Int64 = 0
        var seenParts = Set<Int64>()

        for operation in sorted {
            guard operation.url.scheme?.lowercased() == "https", operation.url.host != nil else {
                throw AppStoreUploadError.invalidOperations("an operation URL is not HTTPS")
            }
            guard !operation.method.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AppStoreUploadError.invalidOperations("an operation has no HTTP method")
            }
            guard operation.method == "PUT" else {
                throw AppStoreUploadError.invalidOperations("an operation uses an unsafe HTTP method")
            }
            guard operation.offset == nextOffset, operation.length > 0 else {
                throw AppStoreUploadError.invalidOperations("byte ranges are overlapping or incomplete")
            }
            let (end, overflow) = operation.offset.addingReportingOverflow(operation.length)
            guard !overflow, end <= fileSize else {
                throw AppStoreUploadError.invalidOperations("a byte range extends past the IPA")
            }
            if let part = operation.partNumber {
                guard part > 0 else {
                    throw AppStoreUploadError.invalidOperations("a multipart part number is not positive")
                }
                guard seenParts.insert(part).inserted else {
                    throw AppStoreUploadError.invalidOperations("duplicate multipart part number \(part)")
                }
            }
            try validate(headers: operation.headers)
            nextOffset = end
        }

        guard nextOffset == fileSize else {
            throw AppStoreUploadError.invalidOperations("byte ranges do not cover the complete IPA")
        }
    }

    private static func validate(headers: [AppStoreUploadHeader]) throws {
        for header in headers {
            guard !header.name.isEmpty,
                  !containsHTTPLineBreak(header.name),
                  !containsHTTPLineBreak(header.value)
            else {
                throw AppStoreUploadError.invalidOperations("an operation header contains invalid characters")
            }
        }
    }

    private static func containsHTTPLineBreak(_ value: String) -> Bool {
        value.utf8.contains(0x0D) || value.utf8.contains(0x0A)
    }

    static let uploadCopyBufferSize = 1024 * 1024

    static func prepareUploadSource(
        _ url: URL,
        operation: AppStoreUploadOperation,
        fileSize: Int64
    ) throws -> PreparedUploadSource {
        if operation.offset == 0, operation.length == fileSize {
            return PreparedUploadSource(
                uploadSource: .init(fileURL: url, length: operation.length),
                temporaryFileURL: nil
            )
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("xtool-upload-part-\(UUID().uuidString).tmp")
        #if os(Windows)
        let temporaryAttributes: [FileAttributeKey: Any]? = nil
        #else
        let temporaryAttributes: [FileAttributeKey: Any]? = [.posixPermissions: 0o600]
        #endif
        guard FileManager.default.createFile(
            atPath: temporaryURL.path,
            contents: nil,
            attributes: temporaryAttributes
        ) else {
            throw AppStoreUploadError.invalidArtifact("could not create a temporary upload range")
        }

        do {
            let input = try FileHandle(forReadingFrom: url)
            defer { try? input.close() }
            let output = try FileHandle(forWritingTo: temporaryURL)
            defer { try? output.close() }

            try input.seek(toOffset: UInt64(operation.offset))
            var remaining = operation.length
            while remaining > 0 {
                let requested = Int(min(Int64(uploadCopyBufferSize), remaining))
                guard let chunk = try input.read(upToCount: requested), !chunk.isEmpty else {
                    throw AppStoreUploadError.invalidArtifact("could not read an upload byte range")
                }
                try output.write(contentsOf: chunk)
                remaining -= Int64(chunk.count)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }

        return PreparedUploadSource(
            uploadSource: .init(fileURL: temporaryURL, length: operation.length),
            temporaryFileURL: temporaryURL
        )
    }

    static func checksums(of url: URL) throws -> AppStoreUploadChecksums {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var sha256 = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            sha256.update(data: chunk)
        }

        return AppStoreUploadChecksums(sha256: sha256.finalize().hexString)
    }
}

struct PreparedUploadSource {
    var uploadSource: AppStoreUploadSource
    var temporaryFileURL: URL?

    func removeTemporaryFile() {
        guard let temporaryFileURL else { return }
        try? FileManager.default.removeItem(at: temporaryFileURL)
    }
}

private extension Sequence where Element == UInt8 {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
