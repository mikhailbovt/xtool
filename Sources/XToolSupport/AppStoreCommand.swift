import Foundation
import ArgumentParser
import Dependencies
import XKit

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
            preflight: { try await metadataReader.read($0) },
            metadata: { info in
                print("Bundle ID: \(info.bundleIdentifier)")
                print("Version: \(info.shortVersion) (\(info.buildVersion))")
            },
            progress: { progress in
                switch progress {
                case .reserving:
                    print("Reserving build upload...")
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

struct AppStoreCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "app-store",
        abstract: "Build distribution and App Store Connect operations",
        subcommands: [AppStoreUploadCommand.self]
    )
}
