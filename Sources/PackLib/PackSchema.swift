import Foundation
import Yams
import XUtils

public struct PackSchemaBase: Codable, Sendable {
    public enum Version: Int, Codable, Sendable {
        case v1 = 1
    }

    public var version: Version

    public var orgID: String?
    public var bundleID: String?

    public var product: String?

    public var infoPath: String?
    public var entitlementsPath: String?

    public var iconPath: String?
    /// A precompiled asset catalog produced by Apple's `actool` on macOS.
    /// The file must be named Assets.car. xtool cannot compile `.xcassets`
    /// with the redistributable Linux toolchain.
    public var compiledAssetsPath: String?
    /// A dedicated output directory produced by `actool --compile`.
    /// xtool packages the compiled Assets.car and generated app icon PNGs
    /// from this directory at the root of the application bundle.
    public var compiledAssetsDirectoryPath: String?
    /// The partial Info.plist emitted alongside Assets.car by `actool`.
    public var compiledAssetInfoPath: String?
    public var appIconName: String?
    public var resources: [String]?

    public var extensions: [Extension]?

    public struct Extension: Codable, Sendable {
        public var product: String
        public var bundleID: String?
        public var infoPath: String
        public var resources: [String]?
        public var entitlementsPath: String?
    }
}

@dynamicMemberLookup
public struct PackSchema: Sendable {
    public typealias Extension = PackSchemaBase.Extension

    public enum IDSpecifier: Sendable {
        case orgID(String)
        case bundleID(String)

        func formBundleID(product: String) -> String {
            switch self {
            case .orgID(let orgID): "\(orgID).\(product)"
            case .bundleID(let bundleID): bundleID
            }
        }
    }

    public let base: PackSchemaBase
    public let idSpecifier: IDSpecifier

    public init(validating base: PackSchemaBase) throws {
        self.base = base

        if base.version != .v1 {
            throw StringError("xtool.yml: Unsupported schema version: \(base.version.rawValue)")
        }

        switch (base.bundleID, base.orgID) {
        case (let bundleID?, _):
            idSpecifier = .bundleID(bundleID)
        case (nil, let orgID?):
            idSpecifier = .orgID(orgID)
        case (nil, nil):
            throw StringError("xtool.yml: Must specify either orgID or bundleID")
        }

        if let iconPath = base.iconPath {
            let ext = URL(fileURLWithPath: iconPath).pathExtension
            guard ext == "png" else {
                throw StringError("xtool.yml: iconPath should have a 'png' path extension. Got '\(ext)'.")
            }
        }

        try Self.validateCompiledAssets(in: base)

        if let appIconName = base.appIconName, appIconName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw StringError("xtool.yml: appIconName cannot be empty.")
        }
    }

    private static func validateCompiledAssets(in base: PackSchemaBase) throws {
        if let compiledAssetsPath = base.compiledAssetsPath {
            let name = URL(fileURLWithPath: compiledAssetsPath).lastPathComponent
            guard name == "Assets.car" else {
                throw StringError("xtool.yml: compiledAssetsPath must point to a file named 'Assets.car'.")
            }
        }

        if base.compiledAssetsPath != nil, base.compiledAssetsDirectoryPath != nil {
            throw StringError(
                "xtool.yml: Specify either compiledAssetsPath or compiledAssetsDirectoryPath, not both."
            )
        }

        if let compiledAssetsDirectoryPath = base.compiledAssetsDirectoryPath,
           compiledAssetsDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw StringError("xtool.yml: compiledAssetsDirectoryPath cannot be empty.")
        }

        if let compiledAssetInfoPath = base.compiledAssetInfoPath {
            guard base.compiledAssetsPath != nil || base.compiledAssetsDirectoryPath != nil else {
                throw StringError(
                    "xtool.yml: compiledAssetInfoPath requires compiledAssetsPath "
                        + "or compiledAssetsDirectoryPath."
                )
            }
            let ext = URL(fileURLWithPath: compiledAssetInfoPath).pathExtension
            guard ext == "plist" else {
                throw StringError("xtool.yml: compiledAssetInfoPath should have a 'plist' path extension.")
            }
        }
    }

    // swiftlint:disable:next force_try
    public static let `default` = try! PackSchema(validating: .init(
        version: .v1,
        orgID: "com.example"
    ))

    public init(url: URL) async throws {
        let data = try await Data(reading: url)
        let base = try YAMLDecoder().decode(PackSchemaBase.self, from: data)
        try self.init(validating: base)
    }

    public subscript<Subject>(dynamicMember keyPath: KeyPath<PackSchemaBase, Subject>) -> Subject {
        self.base[keyPath: keyPath]
    }
}
