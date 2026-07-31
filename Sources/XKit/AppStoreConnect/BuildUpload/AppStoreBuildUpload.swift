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

public struct AppStorePresignedTransport: Sendable {
    public var send: @Sendable (_ operation: AppStoreUploadOperation, _ body: Data) async throws -> Void

    public init(
        send: @Sendable @escaping (AppStoreUploadOperation, Data) async throws -> Void
    ) {
        self.send = send
    }
}

public struct AppStoreUploadPollingPolicy: Sendable {
    public var interval: Duration
    public var timeout: Duration

    public init(interval: Duration = .seconds(15), timeout: Duration = .seconds(30 * 60)) {
        self.interval = interval
        self.timeout = timeout
    }
}

public enum AppStoreUploadProgress: Sendable, Equatable {
    case reserving
    case uploading(part: Int, count: Int)
    case committing
    case processing
    case complete(warnings: [AppStoreUploadStateDetail])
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
        var commitStarted = false

        do {
            let reservation = try await api.reserveFile(upload.id, ipa.lastPathComponent, fileSize)
            try Self.validate(operations: reservation.operations, fileSize: fileSize)

            let checksums = try Self.checksums(of: ipa)
            for (index, operation) in reservation.operations.enumerated() {
                try Task.checkCancellation()
                progress(.uploading(part: index + 1, count: reservation.operations.count))
                let body = try Self.read(ipa, offset: operation.offset, length: operation.length)
                try await presignedTransport.send(operation, body)
            }

            progress(.committing)
            // The PATCH may have reached Apple even if its response is lost. From
            // this point onward deletion is unsafe because it can race a valid commit.
            commitStarted = true
            try await api.commitFile(reservation.id, checksums)

            progress(.processing)
            return try await poll(uploadID: upload.id, progress: progress)
        } catch {
            if !commitStarted {
                try? await api.deleteBuildUpload(upload.id)
            }
            throw error
        }
    }

    private func poll(
        uploadID: String,
        progress: @Sendable (AppStoreUploadProgress) -> Void
    ) async throws -> AppStoreBuildUploadRecord {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: pollingPolicy.timeout)

        while clock.now < deadline {
            try Task.checkCancellation()
            let status = try await api.getBuildUpload(uploadID)
            switch status.state {
            case .complete:
                progress(.complete(warnings: status.warnings))
                return status
            case .failed:
                throw AppStoreUploadError.processingFailed(uploadID: uploadID, details: status.errors)
            case .awaitingUpload, .processing, .unknown:
                try await sleep(pollingPolicy.interval)
            }
        }

        throw AppStoreUploadError.processingTimedOut(uploadID: uploadID)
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
            for header in operation.headers {
                guard !header.name.isEmpty,
                      !header.name.contains("\r"),
                      !header.name.contains("\n"),
                      !header.value.contains("\r"),
                      !header.value.contains("\n")
                else {
                    throw AppStoreUploadError.invalidOperations("an operation header contains invalid characters")
                }
            }
            nextOffset = end
        }

        guard nextOffset == fileSize else {
            throw AppStoreUploadError.invalidOperations("byte ranges do not cover the complete IPA")
        }
    }

    static func read(_ url: URL, offset: Int64, length: Int64) throws -> Data {
        guard length <= Int.max else {
            throw AppStoreUploadError.invalidOperations("an upload byte range is too large")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        guard let data = try handle.read(upToCount: Int(length)), data.count == Int(length) else {
            throw AppStoreUploadError.invalidArtifact("could not read an upload byte range")
        }
        return data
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

private extension Sequence where Element == UInt8 {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
