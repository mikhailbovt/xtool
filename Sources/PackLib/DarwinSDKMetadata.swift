import Foundation
import Subprocess

/// Metadata describing the Apple SDK used for a cross-compiled Darwin product.
///
/// Apple records this information both in `LC_BUILD_VERSION` and in the
/// product's Info.plist.  SwiftPM currently gives ld64.lld the deployment
/// target, but not the SDK version, when cross-compiling on Linux.  Keeping the
/// SDK facts in one value prevents the two representations from drifting.
public struct DarwinSDKMetadata: Codable, Equatable, Sendable {
    public static let originMetadataFilename = "xtool-sdk-origin.json"

    public struct Origin: Codable, Equatable, Sendable {
        public var xcode: String?
        public var xcodeBuild: String?

        public init(xcode: String? = nil, xcodeBuild: String? = nil) {
            self.xcode = xcode
            self.xcodeBuild = xcodeBuild
        }
    }

    public var platformName: String
    public var platformVersion: String
    public var platformBuild: String?
    public var sdkName: String
    public var sdkBuild: String?
    public var compiler: String?
    public var xcode: String?
    public var xcodeBuild: String?
    public var buildMachineOSBuild: String?

    public init(
        platformName: String,
        platformVersion: String,
        platformBuild: String? = nil,
        sdkName: String,
        sdkBuild: String? = nil,
        compiler: String? = nil,
        xcode: String? = nil,
        xcodeBuild: String? = nil,
        buildMachineOSBuild: String? = nil
    ) {
        self.platformName = platformName
        self.platformVersion = platformVersion
        self.platformBuild = platformBuild
        self.sdkName = sdkName
        self.sdkBuild = sdkBuild
        self.compiler = compiler
        self.xcode = xcode
        self.xcodeBuild = xcodeBuild
        self.buildMachineOSBuild = buildMachineOSBuild
    }

    /// Reads SDK facts from the same files Xcode ships in every platform SDK.
    /// No values are guessed: optional Xcode/build-machine fields are emitted
    /// only when the SDK artifact recorded them or the caller supplied an
    /// explicit, truthful override.
    public static func load(
        sdkRoot: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> DarwinSDKMetadata {
        let settingsURL = sdkRoot.appendingPathComponent("SDKSettings.json")
        let settingsData = try Data(contentsOf: settingsURL)
        guard let settings = try JSONSerialization.jsonObject(with: settingsData) as? [String: Any] else {
            throw DarwinSDKMetadataError.invalidSDKSettings(settingsURL)
        }

        guard let version = nonEmptyString(settings["Version"]) else {
            throw DarwinSDKMetadataError.missingSDKSetting("Version", settingsURL)
        }

        let defaultProperties = settings["DefaultProperties"] as? [String: Any]
        let platformName = nonEmptyString(defaultProperties?["PLATFORM_NAME"]) ?? "iphoneos"
        let canonicalName = nonEmptyString(settings["CanonicalName"]) ?? "\(platformName)\(version)"
        let compiler = nonEmptyString(defaultProperties?["DEFAULT_COMPILER"])

        let systemVersionURL = sdkRoot
            .appendingPathComponent("System/Library/CoreServices/SystemVersion.plist")
        let systemVersion: [String: Any]
        if let data = try? Data(contentsOf: systemVersionURL),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
           let dictionary = plist as? [String: Any]
        {
            systemVersion = dictionary
        } else {
            systemVersion = [:]
        }
        let sdkBuild = nonEmptyString(systemVersion["ProductBuildVersion"])

        let artifactRoot = findArtifactRoot(startingAt: sdkRoot)
        let origin: Origin? = artifactRoot.flatMap { root in
            let url = root.appendingPathComponent(originMetadataFilename)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(Origin.self, from: data)
        }

        return DarwinSDKMetadata(
            platformName: platformName,
            platformVersion: version,
            platformBuild: sdkBuild,
            sdkName: canonicalName,
            sdkBuild: sdkBuild,
            compiler: compiler,
            xcode: nonEmptyString(environment["XTOOL_DTXCODE"]) ?? origin?.xcode,
            xcodeBuild: nonEmptyString(environment["XTOOL_DTXCODE_BUILD"]) ?? origin?.xcodeBuild,
            buildMachineOSBuild: nonEmptyString(environment["XTOOL_BUILD_MACHINE_OS_BUILD"])
        )
    }

    /// Finds the iPhoneOS SDK selected by SwiftPM for the supplied Swift SDK.
    public static func discover(
        triple: String,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) async throws -> DarwinSDKMetadata? {
        guard triple.contains("apple-ios"), !triple.contains("simulator") else { return nil }

        let sdkRoot: URL
        if let override = nonEmptyString(environment["XTOOL_IOS_SDK_ROOT"]) {
            sdkRoot = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            #if os(macOS)
            let result = try await Subprocess.run(
                .path("/usr/bin/xcrun"),
                arguments: ["--sdk", "iphoneos", "--show-sdk-path"],
                output: .string(limit: .max)
            ).checkSuccess()
            guard let path = nonEmptyString(result.standardOutput) else { return nil }
            sdkRoot = URL(fileURLWithPath: path, isDirectory: true)
            #else
            let result = try await Subprocess.run(
                .name("swift"),
                arguments: ["sdk", "configure", "--show-configuration", "darwin", triple],
                output: .string(limit: .max),
                error: .string(limit: .max)
            ).checkSuccess()
            guard let output = result.standardOutput,
                  let path = parseSDKRootPath(configuration: output)
            else {
                return nil
            }
            sdkRoot = URL(fileURLWithPath: path, isDirectory: true)
            #endif
        }

        return try load(sdkRoot: sdkRoot, environment: environment)
    }

    public var infoPlistEntries: [String: String] {
        var entries = [
            "DTPlatformName": platformName,
            "DTPlatformVersion": platformVersion,
            "DTSDKName": sdkName,
        ]
        if let platformBuild { entries["DTPlatformBuild"] = platformBuild }
        if let sdkBuild { entries["DTSDKBuild"] = sdkBuild }
        if let compiler { entries["DTCompiler"] = compiler }
        if let xcode { entries["DTXcode"] = xcode }
        if let xcodeBuild { entries["DTXcodeBuild"] = xcodeBuild }
        if let buildMachineOSBuild { entries["BuildMachineOSBuild"] = buildMachineOSBuild }
        return entries
    }

    public static func parseSDKRootPath(configuration: String) -> String? {
        for line in configuration.split(whereSeparator: \Character.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == "sdkRootPath" else {
                continue
            }
            return nonEmptyString(String(parts[1]).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    /// Converts Xcode's human version to the compact `DTXcode` representation.
    /// For example, 16.4 becomes 1640 and 16.4.1 becomes 1641.
    public static func xcodeVersionCode(_ version: String) -> String? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\Character.isNumber) }),
              let major = Int(parts[0]),
              let minor = Int(parts[1]),
              (0...99).contains(major),
              (0...9).contains(minor)
        else {
            return nil
        }
        let patch = parts.count == 3 ? Int(parts[2]) : 0
        guard let patch, (0...9).contains(patch) else { return nil }
        return "\(major)\(minor)\(patch)"
    }

    private static func findArtifactRoot(startingAt sdkRoot: URL) -> URL? {
        var current = sdkRoot.standardizedFileURL
        while current.path != current.deletingLastPathComponent().path {
            if FileManager.default.fileExists(atPath: current.appendingPathComponent("swift-sdk.json").path) {
                return current
            }
            current.deleteLastPathComponent()
        }
        return nil
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public enum DarwinSDKMetadataError: Error, CustomStringConvertible, Sendable {
    case invalidSDKSettings(URL)
    case missingSDKSetting(String, URL)

    public var description: String {
        switch self {
        case .invalidSDKSettings(let url):
            "Invalid SDKSettings.json at '\(url.path)'"
        case .missingSDKSetting(let key, let url):
            "SDKSettings.json at '\(url.path)' is missing '\(key)'"
        }
    }
}
