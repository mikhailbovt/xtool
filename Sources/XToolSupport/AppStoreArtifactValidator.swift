import Dependencies
import Foundation
import PackLib
import XKit
import XUtils

enum AppStoreArtifactValidationError: LocalizedError, Equatable {
    case artifactMissing(String)
    case unsupportedArtifact(String)
    case invalidIPA(String)
    case validationFailed(Int)

    var errorDescription: String? {
        switch self {
        case .artifactMissing(let path):
            "App Store artifact does not exist at '\(path)'."
        case .unsupportedArtifact(let path):
            "Expected an .ipa archive or .app bundle, got '\(path)'."
        case .invalidIPA(let reason):
            "Invalid IPA: \(reason)"
        case .validationFailed(let count):
            "App Store validation failed with \(count) error\(count == 1 ? "" : "s")."
        }
    }
}

enum AppStoreArtifactValidator {
    static func validate(
        artifactAt artifactURL: URL,
        mode: AppStoreValidationMode = .upload
    ) async throws -> AppStoreValidationReport {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: artifactURL.path, isDirectory: &isDirectory) else {
            throw AppStoreArtifactValidationError.artifactMissing(artifactURL.path)
        }

        switch artifactURL.pathExtension.lowercased() {
        case "app" where isDirectory.boolValue:
            return validateApplication(at: artifactURL, mode: mode)
        case "ipa" where !isDirectory.boolValue:
            return try await validateIPA(at: artifactURL, mode: mode)
        default:
            throw AppStoreArtifactValidationError.unsupportedArtifact(artifactURL.path)
        }
    }

    static func requireReadyForUpload(artifactAt artifactURL: URL) async throws {
        let report = try await validate(artifactAt: artifactURL, mode: .upload)
        printReport(report)
        guard report.isValid else {
            throw AppStoreArtifactValidationError.validationFailed(report.errors.count)
        }
    }

    static func printReport(_ report: AppStoreValidationReport) {
        for issue in report.issues {
            print("\(issue.severity.rawValue.uppercased()) [\(issue.code)] \(issue.message)")
        }

        if report.isValid {
            print(
                "App Store validation passed with \(report.warnings.count) "
                    + "warning\(report.warnings.count == 1 ? "" : "s")."
            )
        } else {
            print(
                "App Store validation found \(report.errors.count) "
                    + "error\(report.errors.count == 1 ? "" : "s") and "
                    + "\(report.warnings.count) warning\(report.warnings.count == 1 ? "" : "s")."
            )
        }
    }

    private static func validateIPA(
        at ipaURL: URL,
        mode: AppStoreValidationMode
    ) async throws -> AppStoreValidationReport {
        @Dependency(\.zipCompressor) var compressor

        let temporaryDirectory = try TemporaryDirectory(name: "AppStoreValidation")
        let extractionRoot = temporaryDirectory.url
        defer { withExtendedLifetime(temporaryDirectory) {} }

        do {
            try await compressor.decompress(file: ipaURL, in: extractionRoot) { _ in }
        } catch {
            throw AppStoreArtifactValidationError.invalidIPA("the archive could not be extracted")
        }

        let payload = extractionRoot.appendingPathComponent("Payload", isDirectory: true)
        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(
                at: payload,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw AppStoreArtifactValidationError.invalidIPA("Payload directory is missing or unreadable")
        }

        let applications = try contents.filter { url in
            guard url.pathExtension.lowercased() == "app" else { return false }
            return try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        }
        guard applications.count == 1, let application = applications.first else {
            throw AppStoreArtifactValidationError.invalidIPA(
                "Payload must contain exactly one top-level .app bundle; found \(applications.count)"
            )
        }

        return validateApplication(at: application, mode: mode)
    }

    private static func validateApplication(
        at application: URL,
        mode: AppStoreValidationMode
    ) -> AppStoreValidationReport {
        var report = AppStoreBundleValidator.validate(appAt: application, mode: mode)
        guard case .upload = mode else { return report }

        let profileURL = application.appendingPathComponent("embedded.mobileprovision")
        guard let profileData = try? Data(contentsOf: profileURL), !profileData.isEmpty else {
            return report
        }

        let profile: Mobileprovision.Digest
        do {
            profile = try Mobileprovision(data: profileData).verifiedDigest()
        } catch Mobileprovision.Error.untrustedProfile {
            report.issues.append(.init(
                severity: .error,
                code: "signing.profile-untrusted",
                message: "The embedded provisioning profile is not signed by Apple's provisioning service."
            ))
            return report
        } catch {
            report.issues.append(.init(
                severity: .error,
                code: "signing.profile-malformed",
                message: "The embedded provisioning profile could not be decoded."
            ))
            return report
        }

        validateProfile(profile, for: application, report: &report)
        report.issues.append(.init(
            severity: .warning,
            code: "signing.code-directory-unverified",
            message: "Local preflight found code-signing resources but does not replace Apple's CodeDirectory verification."
        ))
        return report
    }

    private static func validateProfile(
        _ profile: Mobileprovision.Digest,
        for application: URL,
        report: inout AppStoreValidationReport
    ) {
        func issue(_ code: String, _ message: String) {
            report.issues.append(.init(severity: .error, code: code, message: message))
        }

        let now = Date()
        guard profile.creationDate <= now, now < profile.expirationDate else {
            issue("signing.profile-expired", "The embedded provisioning profile is not currently valid.")
            return
        }
        guard profile.devices.isEmpty, !profile.provisionsAllDevices else {
            issue("signing.profile-distribution", "The embedded profile is for device or enterprise distribution.")
            return
        }
        guard profile.teamIdentifiers.count == 1,
              let teamIdentifier = profile.teamIdentifiers.first?.rawValue
        else {
            issue("signing.profile-team", "The embedded profile must contain exactly one team identifier.")
            return
        }
        guard profile.certificates.count == 1,
              let distributionCertificate = profile.certificates.first,
              let identity = try? distributionCertificate.developerIdentity(),
              let certificateTeamIdentifier = try? distributionCertificate.teamID(),
              identity.hasPrefix("Apple Distribution:") || identity.hasPrefix("iPhone Distribution:"),
              certificateTeamIdentifier == teamIdentifier,
              distributionCertificate.isValid(at: now)
        else {
            issue(
                "signing.profile-certificate",
                "The embedded App Store profile must contain one currently valid distribution certificate."
            )
            return
        }

        let bundleIdentifier: String
        do {
            let infoData = try Data(contentsOf: application.appendingPathComponent("Info.plist"))
            let propertyList = try PropertyListSerialization.propertyList(from: infoData, format: nil)
            guard let info = propertyList as? [String: Any],
                  let identifier = info["CFBundleIdentifier"] as? String,
                  !identifier.isEmpty
            else {
                issue("signing.profile-app-id", "CFBundleIdentifier is missing from Info.plist.")
                return
            }
            bundleIdentifier = identifier
        } catch {
            issue("signing.profile-app-id", "Info.plist could not be read while validating the profile.")
            return
        }

        do {
            let entitlements = try profile.entitlements.entitlements()
            let applicationIdentifier = entitlements
                .compactMap { $0 as? ApplicationIdentifierEntitlement }
                .first?.rawValue
            let getTaskAllow = entitlements
                .compactMap { $0 as? GetTaskAllowEntitlement }
                .first?.rawValue
            let expectedIdentifier = "\(teamIdentifier).\(bundleIdentifier)"
            guard applicationIdentifier == expectedIdentifier else {
                issue(
                    "signing.profile-app-id",
                    "The profile application identifier does not exactly match '\(expectedIdentifier)'."
                )
                return
            }
            guard getTaskAllow == false else {
                issue("signing.profile-debuggable", "The embedded profile permits debugging.")
                return
            }
        } catch {
            issue("signing.profile-entitlements", "The profile entitlements could not be decoded.")
        }
    }
}
