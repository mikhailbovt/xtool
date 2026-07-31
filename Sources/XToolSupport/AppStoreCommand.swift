import Foundation
import ArgumentParser
import Dependencies
import XKit
import PackLib

struct AppStoreValidateCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "validate",
        abstract: "Run deterministic App Store checks on an .app bundle or .ipa archive"
    )

    @Argument(help: "Path to an .app bundle or .ipa archive")
    var artifactPath: String

    @Flag(help: "Validate the bundle before distribution signing")
    var unsigned = false

    func run() async throws {
        let artifact = URL(fileURLWithPath: artifactPath).standardizedFileURL
        let report = try await AppStoreArtifactValidator.validate(
            artifactAt: artifact,
            mode: unsigned ? .bundle : .upload
        )
        AppStoreArtifactValidator.printReport(report)
        guard report.isValid else {
            throw AppStoreArtifactValidationError.validationFailed(report.errors.count)
        }
    }
}

struct AppStoreUploadWorkflow: Sendable {
    var uploader: AppStoreBuildUploader

    func upload(
        ipa: URL,
        preflight: @Sendable (URL) async throws -> AppStoreIPAInfo,
        metadata: @Sendable (AppStoreIPAInfo) -> Void = { _ in },
        progress: @Sendable (AppStoreUploadProgress) -> Void = { _ in }
    ) async throws -> AppStoreBuildUploadRecord {
        // Integration point for local signature/profile validation and metadata
        // extraction. It must finish before the uploader can create a reservation.
        let info = try await preflight(ipa)
        metadata(info)
        return try await uploader.upload(ipa: ipa, info: info, progress: progress)
    }
}

struct AppStoreUploadCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "upload",
        abstract: "Upload an App Store-signed IPA with the App Store Connect API"
    )

    @Argument(help: "Path to the App Store-signed IPA")
    var ipaPath: String

    @Option(help: "Seconds between App Store Connect processing checks")
    var pollInterval: Double = 15

    @Option(help: "Maximum seconds to wait for Apple to process the upload")
    var timeout: Double = 30 * 60

    func run() async throws {
        let pollDuration = try Self.duration(seconds: pollInterval, option: "--poll-interval")
        let timeoutDuration = try Self.duration(seconds: timeout, option: "--timeout")

        guard let auth = try AuthToken.savedIfPresent(),
              case .appStoreConnect(let key) = auth
        else {
            throw Console.Error(
                "App Store uploads require an App Store Connect API key. "
                    + "Run `xtool auth login --mode key` first."
            )
        }

        let ipa = URL(fileURLWithPath: ipaPath).standardizedFileURL
        @Dependency(\.zipCompressor) var zipCompressor
        let metadataReader = IPAMetadataReader { source, destination in
            try await zipCompressor.decompress(file: source, in: destination) { _ in }
        }

        let api = AppStoreBuildUploadAPI.live(key: ASCKey(
            id: key.id,
            issuerID: key.issuerID,
            pem: key.pem
        ))
        let uploader = AppStoreBuildUploader(
            api: api,
            presignedTransport: .live(),
            pollingPolicy: .init(
                interval: pollDuration,
                timeout: timeoutDuration
            )
        )
        let operation = AppStoreUploadWorkflow(
            uploader: uploader
        )

        print("Inspecting IPA...")
        let result = try await operation.upload(
            ipa: ipa,
            preflight: {
                try await AppStoreArtifactValidator.requireReadyForUpload(artifactAt: $0)
                return try await metadataReader.read($0)
            },
            metadata: { info in
                print("Bundle ID: \(info.bundleIdentifier)")
                print("Version: \(info.shortVersion) (\(info.buildVersion))")
            },
            progress: { progress in
                switch progress {
                case .reserving:
                    print("Reserving build upload...")
                case .reserved(let uploadID):
                    print("Upload ID: \(uploadID)")
                case .uploading(let part, let count):
                    print("Uploading part \(part)/\(count)...")
                case .committing:
                    print("Committing uploaded file...")
                case .processing:
                    print("Waiting for App Store Connect processing...")
                case .complete(let warnings):
                    print("Build upload complete.")
                    for warning in warnings {
                        let text = [warning.code, warning.description]
                            .compactMap { $0 }
                            .joined(separator: ": ")
                        if !text.isEmpty { print("Warning: \(AppStoreUploadError.sanitize(text))") }
                    }
                }
            }
        )
        print("Upload ID: \(result.id)")
    }

    private static func duration(seconds: Double, option: String) throws -> Duration {
        let maximum = Double(Int64.max) / 1_000
        guard seconds.isFinite, seconds > 0, seconds <= maximum else {
            throw Console.Error("\(option) must be a finite positive number of seconds.")
        }
        return .milliseconds(Int64(seconds * 1_000))
    }
}

struct AppStoreStatusCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Resume monitoring an existing App Store build upload"
    )

    @Argument(help: "Build upload ID printed by `xtool app-store upload`")
    var uploadID: String

    @Option(help: "Seconds between App Store Connect processing checks")
    var pollInterval: Double = 15

    @Option(help: "Maximum seconds to wait for Apple to process the upload")
    var timeout: Double = 30 * 60

    func run() async throws {
        let pollDuration = try Self.duration(seconds: pollInterval, option: "--poll-interval")
        let timeoutDuration = try Self.duration(seconds: timeout, option: "--timeout")
        let normalizedUploadID = uploadID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedUploadID.isEmpty else {
            throw Console.Error("The build upload ID must not be empty.")
        }

        guard let auth = try AuthToken.savedIfPresent(),
              case .appStoreConnect(let key) = auth
        else {
            throw Console.Error(
                "App Store status checks require an App Store Connect API key. "
                    + "Run `xtool auth login --mode key` first."
            )
        }

        let uploader = AppStoreBuildUploader(
            api: .live(key: ASCKey(id: key.id, issuerID: key.issuerID, pem: key.pem)),
            presignedTransport: .init { _, _ in },
            pollingPolicy: .init(interval: pollDuration, timeout: timeoutDuration)
        )

        print("Upload ID: \(normalizedUploadID)")
        let result = try await uploader.resume(uploadID: normalizedUploadID) { progress in
            switch progress {
            case .processing:
                print("Waiting for App Store Connect processing...")
            case .complete(let warnings):
                print("Build upload complete.")
                for warning in warnings {
                    let text = [warning.code, warning.description]
                        .compactMap { $0 }
                        .joined(separator: ": ")
                    if !text.isEmpty { print("Warning: \(AppStoreUploadError.sanitize(text))") }
                }
            case .reserving, .reserved, .uploading, .committing:
                break
            }
        }
        print("Final state: \(Self.describe(result.state))")
    }

    private static func describe(_ state: AppStoreBuildUploadRecord.State) -> String {
        switch state {
        case .awaitingUpload: "awaiting upload"
        case .processing: "processing"
        case .failed: "failed"
        case .complete: "complete"
        case .unknown(let value): "unknown (\(AppStoreUploadError.sanitize(value)))"
        }
    }

    private static func duration(seconds: Double, option: String) throws -> Duration {
        let maximum = Double(Int64.max) / 1_000
        guard seconds.isFinite, seconds > 0, seconds <= maximum else {
            throw Console.Error("\(option) must be a finite positive number of seconds.")
        }
        return .milliseconds(Int64(seconds * 1_000))
    }
}

struct AppStoreCancelCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "cancel",
        abstract: "Delete an App Store build upload that is still awaiting file commit"
    )

    @Argument(help: "Build upload ID printed by `xtool app-store upload`")
    var uploadID: String

    func run() async throws {
        let normalizedUploadID = uploadID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedUploadID.isEmpty else {
            throw Console.Error("The build upload ID must not be empty.")
        }

        guard let auth = try AuthToken.savedIfPresent(),
              case .appStoreConnect(let key) = auth
        else {
            throw Console.Error(
                "Cancelling an App Store build upload requires an App Store Connect API key. "
                    + "Run `xtool auth login --mode key` first."
            )
        }

        let uploader = AppStoreBuildUploader(
            api: .live(key: ASCKey(id: key.id, issuerID: key.issuerID, pem: key.pem)),
            presignedTransport: .init { _, _ in }
        )
        switch try await uploader.cancel(uploadID: normalizedUploadID) {
        case .cancelled:
            print("Cancelled build upload \(normalizedUploadID).")
        case .alreadyGone:
            print("Build upload \(normalizedUploadID) is already gone.")
        }
    }
}

struct AppStoreCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "app-store",
        abstract: "Build distribution and App Store Connect operations",
        subcommands: [
            AppStoreValidateCommand.self,
            AppStoreUploadCommand.self,
            AppStoreStatusCommand.self,
            AppStoreCancelCommand.self,
        ]
    )
}
