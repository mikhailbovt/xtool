import Foundation

public struct AppStoreValidationIssue: Equatable, Sendable {
    public enum Severity: String, Equatable, Sendable {
        case error
        case warning
    }

    public var severity: Severity
    public var code: String
    public var message: String

    public init(severity: Severity, code: String, message: String) {
        self.severity = severity
        self.code = code
        self.message = message
    }
}

public struct AppStoreValidationReport: Sendable {
    public var issues: [AppStoreValidationIssue]

    public init(issues: [AppStoreValidationIssue]) {
        self.issues = issues
    }

    public var errors: [AppStoreValidationIssue] {
        issues.filter { $0.severity == .error }
    }

    public var warnings: [AppStoreValidationIssue] {
        issues.filter { $0.severity == .warning }
    }

    public var isValid: Bool { errors.isEmpty }
}

public enum AppStoreValidationMode: Sendable {
    /// Validate the portable bundle shape before distribution signing.
    case bundle
    /// Validate a signed bundle immediately before an App Store upload.
    case upload
}

/// Performs deterministic checks that catch common differences between a
/// device-installable xtool bundle and an App Store-shaped bundle.
///
/// This is intentionally not presented as a replacement for Apple's server
/// validation. It catches defects locally before a potentially expensive
/// upload, while App Store Connect remains the final authority.
public enum AppStoreBundleValidator {
    // The validator intentionally aggregates independent bundle checks into one deterministic report.
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    public static func validate(
        appAt appURL: URL,
        mode: AppStoreValidationMode = .bundle
    ) -> AppStoreValidationReport {
        var issues: [AppStoreValidationIssue] = []

        func issue(_ severity: AppStoreValidationIssue.Severity, _ code: String, _ message: String) {
            issues.append(.init(severity: severity, code: code, message: message))
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: appURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              appURL.pathExtension == "app"
        else {
            issue(.error, "bundle.not-app", "Expected an existing .app directory at '\(appURL.path)'.")
            return .init(issues: issues)
        }

        let infoURL = appURL.appendingPathComponent("Info.plist")
        let info: [String: Any]
        do {
            let data = try Data(contentsOf: infoURL)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            guard let dictionary = plist as? [String: Any] else {
                issue(.error, "plist.not-dictionary", "Info.plist must contain a dictionary.")
                return .init(issues: issues)
            }
            info = dictionary
        } catch {
            issue(.error, "plist.unreadable", "Could not read Info.plist: \(error)")
            return .init(issues: issues)
        }

        func string(_ key: String) -> String? {
            guard let value = info[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        if string("CFBundlePackageType") != "APPL" {
            issue(.error, "plist.package-type", "CFBundlePackageType must be APPL.")
        }

        if let bundleID = string("CFBundleIdentifier") {
            if bundleID.hasPrefix("XTL-") {
                issue(
                    .error,
                    "plist.development-bundle-id",
                    "CFBundleIdentifier '\(bundleID)' is an xtool device-development identifier, not an App Store identifier."
                )
            }
        } else {
            issue(.error, "plist.bundle-id", "CFBundleIdentifier is missing.")
        }

        let executableURL: URL?
        if let executable = string("CFBundleExecutable") {
            let url = appURL.appendingPathComponent(executable)
            executableURL = url
            if !FileManager.default.fileExists(atPath: url.path) {
                issue(.error, "bundle.executable-missing", "CFBundleExecutable '\(executable)' does not exist.")
            }
        } else {
            executableURL = nil
            issue(.error, "plist.executable", "CFBundleExecutable is missing.")
        }

        let supportedPlatforms = info["CFBundleSupportedPlatforms"] as? [String]
        if supportedPlatforms?.contains("iPhoneOS") != true {
            issue(.error, "plist.platforms", "CFBundleSupportedPlatforms must contain iPhoneOS.")
        }

        if string("MinimumOSVersion") == nil {
            issue(.error, "plist.minimum-os", "MinimumOSVersion is missing.")
        }

        for key in ["CFBundleVersion", "CFBundleShortVersionString"] where string(key) == nil {
            issue(.error, "plist.\(key)", "\(key) is missing from Info.plist.")
        }

        if info["LSRequiresIPhoneOS"] as? Bool != true {
            issue(.error, "plist.requires-iphone-os", "LSRequiresIPhoneOS must be true.")
        }

        if let deviceFamilies = info["UIDeviceFamily"] as? [Int] {
            if deviceFamilies.isEmpty || !deviceFamilies.allSatisfy({ $0 == 1 || $0 == 2 }) {
                issue(.error, "plist.device-family", "UIDeviceFamily must contain iPhone (1), iPad (2), or both.")
            }
        } else {
            issue(.error, "plist.device-family", "UIDeviceFamily is missing or malformed.")
        }

        if string("CFBundleIconName") == nil {
            issue(
                .error,
                "assets.icon-name",
                "CFBundleIconName is missing. Set appIconName and provide a matching precompiled Assets.car."
            )
        }

        let assetsURL = appURL.appendingPathComponent("Assets.car")
        if let attributes = try? FileManager.default.attributesOfItem(atPath: assetsURL.path),
           let size = attributes[.size] as? NSNumber,
           size.intValue > 0 {
            // Presence is the only portable check. Assets.car is a private
            // CoreUI format; Apple's tools perform authoritative validation.
        } else {
            issue(
                .error,
                "assets.compiled-catalog",
                "A non-empty Assets.car is required. Compile the catalog with Xcode/actool on macOS and set compiledAssetsPath."
            )
        }

        let requiredSDKKeys = [
            "DTPlatformName",
            "DTPlatformVersion",
            "DTPlatformBuild",
            "DTSDKName",
            "DTSDKBuild",
        ]
        for key in requiredSDKKeys where string(key) == nil {
            issue(.error, "plist.\(key)", "\(key) is missing from Info.plist.")
        }
        if let platform = string("DTPlatformName"), platform != "iphoneos" {
            issue(.error, "plist.platform-name", "DTPlatformName must be iphoneos, got '\(platform)'.")
        }

        for key in ["DTXcode", "DTXcodeBuild", "BuildMachineOSBuild"] where string(key) == nil {
            issue(
                .warning,
                "plist.\(key)",
                "\(key) is unavailable. Rebuild the Swift SDK with this xtool fork or provide an explicit truthful override."
            )
        }

        let embeddedProfile = appURL.appendingPathComponent("embedded.mobileprovision")
        let signatureResources = appURL.appendingPathComponent("_CodeSignature/CodeResources")
        switch mode {
        case .bundle:
            if !isNonEmptyFile(embeddedProfile) {
                issue(
                    .warning,
                    "signing.profile-missing",
                    "embedded.mobileprovision is missing; validate again after distribution signing."
                )
            }
        case .upload:
            if !isNonEmptyFile(embeddedProfile) {
                issue(
                    .error,
                    "signing.profile-missing",
                    "A signed App Store bundle must contain a non-empty embedded.mobileprovision."
                )
            }
            if !isNonEmptyFile(signatureResources) {
                issue(
                    .error,
                    "signing.code-resources-missing",
                    "A signed App Store bundle must contain non-empty _CodeSignature/CodeResources."
                )
            }
        }

        if let executableURL, FileManager.default.fileExists(atPath: executableURL.path) {
            do {
                let versions = try MachOBuildVersionReader.read(from: Data(contentsOf: executableURL))
                if versions.isEmpty {
                    issue(.error, "macho.build-version-missing", "The executable has no LC_BUILD_VERSION command.")
                }
                for version in versions {
                    if version.platform != .iOS {
                        issue(
                            .error,
                            "macho.platform",
                            "LC_BUILD_VERSION is for platform \(version.platform.rawValue), expected iOS (2)."
                        )
                    }
                    if let plistSDK = string("DTPlatformVersion"),
                       normalizedVersion(plistSDK) != normalizedVersion(version.sdk) {
                        issue(
                            .error,
                            "macho.sdk-mismatch",
                            "LC_BUILD_VERSION SDK \(version.sdk) does not match DTPlatformVersion \(plistSDK)."
                        )
                    }
                    if let plistMinimumOS = string("MinimumOSVersion"),
                       normalizedVersion(plistMinimumOS) != normalizedVersion(version.minimumOS) {
                        issue(
                            .error,
                            "macho.minimum-os-mismatch",
                            "LC_BUILD_VERSION minimum OS \(version.minimumOS) does not match MinimumOSVersion \(plistMinimumOS)."
                        )
                    }
                }
            } catch {
                issue(.error, "macho.unreadable", "Could not inspect LC_BUILD_VERSION: \(error)")
            }
        }

        return .init(issues: issues)
    }

    private static func normalizedVersion(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var values: [Int] = []
        for part in parts {
            guard let value = Int(part) else { return nil }
            values.append(value)
        }
        while values.count < 3 { values.append(0) }
        return values
    }

    private static func isNonEmptyFile(_ url: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let type = attributes[.type] as? FileAttributeType,
              type == .typeRegular,
              let size = attributes[.size] as? NSNumber
        else {
            return false
        }
        return size.intValue > 0
    }
}

public struct MachOBuildVersion: Equatable, Sendable {
    public enum Platform: UInt32, Sendable {
        case macOS = 1
        case iOS = 2
        case tvOS = 3
        case watchOS = 4
        case bridgeOS = 5
        case macCatalyst = 6
        case iOSSimulator = 7
        case tvOSSimulator = 8
        case watchOSSimulator = 9
        case driverKit = 10
        case unknown = 0

        init(rawOrUnknown rawValue: UInt32) {
            self = Platform(rawValue: rawValue) ?? .unknown
        }
    }

    public var platform: Platform
    public var minimumOS: String
    public var sdk: String
}

public enum MachOBuildVersionReader {
    private static let mhMagic64: UInt32 = 0xfeedfacf
    private static let mhCigam64: UInt32 = 0xcffaedfe
    private static let fatMagic: UInt32 = 0xcafebabe
    private static let fatMagic64: UInt32 = 0xcafebabf
    private static let lcBuildVersion: UInt32 = 0x32

    public static func read(from data: Data) throws -> [MachOBuildVersion] {
        guard data.count >= 4 else { throw MachOReadError.truncated }

        let bigMagic = try uint32(data, at: 0, endian: .big)
        if bigMagic == fatMagic || bigMagic == fatMagic64 {
            return try readFat(data, is64: bigMagic == fatMagic64)
        }
        return [try readThin(data)].compactMap { $0 }
    }

    private static func readFat(_ data: Data, is64: Bool) throws -> [MachOBuildVersion] {
        let count = Int(try uint32(data, at: 4, endian: .big))
        let stride = is64 ? 32 : 20
        var versions: [MachOBuildVersion] = []
        for index in 0..<count {
            let base = 8 + index * stride
            let offset: UInt64 = if is64 {
                try uint64(data, at: base + 8, endian: .big)
            } else {
                UInt64(try uint32(data, at: base + 8, endian: .big))
            }
            let size: UInt64 = if is64 {
                try uint64(data, at: base + 16, endian: .big)
            } else {
                UInt64(try uint32(data, at: base + 12, endian: .big))
            }
            let (endOffset, overflow) = offset.addingReportingOverflow(size)
            guard !overflow,
                  offset <= UInt64(Int.max),
                  size <= UInt64(Int.max),
                  endOffset <= UInt64(data.count)
            else {
                throw MachOReadError.truncated
            }
            let slice = data.subdata(in: Int(offset)..<Int(endOffset))
            guard let version = try readThin(slice) else {
                throw MachOReadError.missingBuildVersionInSlice(index)
            }
            versions.append(version)
        }
        return versions
    }

    private static func readThin(_ data: Data) throws -> MachOBuildVersion? {
        let littleMagic = try uint32(data, at: 0, endian: .little)
        let endian: Endian
        switch littleMagic {
        case mhMagic64: endian = .little
        case mhCigam64: endian = .big
        default: throw MachOReadError.unsupportedMagic(littleMagic)
        }

        guard data.count >= 32 else { throw MachOReadError.truncated }
        let commandCount = Int(try uint32(data, at: 16, endian: endian))
        let commandsSize = Int(try uint32(data, at: 20, endian: endian))
        guard 32 + commandsSize <= data.count else { throw MachOReadError.truncated }

        var offset = 32
        for _ in 0..<commandCount {
            let command = try uint32(data, at: offset, endian: endian)
            let size = Int(try uint32(data, at: offset + 4, endian: endian))
            guard size >= 8, offset + size <= data.count else { throw MachOReadError.invalidLoadCommand }
            if command == lcBuildVersion {
                guard size >= 24 else { throw MachOReadError.invalidLoadCommand }
                let platform = try uint32(data, at: offset + 8, endian: endian)
                let minimumOS = try uint32(data, at: offset + 12, endian: endian)
                let sdk = try uint32(data, at: offset + 16, endian: endian)
                return MachOBuildVersion(
                    platform: .init(rawOrUnknown: platform),
                    minimumOS: unpackVersion(minimumOS),
                    sdk: unpackVersion(sdk)
                )
            }
            offset += size
        }
        return nil
    }

    private static func unpackVersion(_ value: UInt32) -> String {
        let major = value >> 16
        let minor = (value >> 8) & 0xff
        let patch = value & 0xff
        return patch == 0 ? "\(major).\(minor)" : "\(major).\(minor).\(patch)"
    }

    private enum Endian { case little, big }

    private static func uint32(_ data: Data, at offset: Int, endian: Endian) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { throw MachOReadError.truncated }
        let bytes = data[offset..<(offset + 4)]
        return switch endian {
        case .little:
            bytes.enumerated().reduce(0) { $0 | (UInt32($1.element) << UInt32($1.offset * 8)) }
        case .big:
            bytes.reduce(0) { ($0 << 8) | UInt32($1) }
        }
    }

    private static func uint64(_ data: Data, at offset: Int, endian: Endian) throws -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { throw MachOReadError.truncated }
        let bytes = data[offset..<(offset + 8)]
        return switch endian {
        case .little:
            bytes.enumerated().reduce(0) { $0 | (UInt64($1.element) << UInt64($1.offset * 8)) }
        case .big:
            bytes.reduce(0) { ($0 << 8) | UInt64($1) }
        }
    }
}

public enum MachOReadError: Error, CustomStringConvertible, Sendable {
    case truncated
    case unsupportedMagic(UInt32)
    case invalidLoadCommand
    case missingBuildVersionInSlice(Int)

    public var description: String {
        switch self {
        case .truncated: "Truncated Mach-O data"
        case .unsupportedMagic(let magic): "Unsupported Mach-O magic 0x\(String(magic, radix: 16))"
        case .invalidLoadCommand: "Invalid Mach-O load command"
        case .missingBuildVersionInSlice(let index): "Mach-O slice \(index) has no LC_BUILD_VERSION command"
        }
    }
}
