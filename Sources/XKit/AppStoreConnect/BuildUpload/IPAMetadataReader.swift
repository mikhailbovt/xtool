import Foundation

public struct IPAMetadataReader: Sendable {
    public typealias Decompress = @Sendable (
        _ ipa: URL,
        _ destination: URL
    ) async throws -> Void

    private var decompress: Decompress

    public init(decompress: @escaping Decompress) {
        self.decompress = decompress
    }

    public func read(_ ipa: URL) async throws -> AppStoreIPAInfo {
        guard ipa.pathExtension.lowercased() == "ipa" else {
            throw AppStoreUploadError.invalidArtifact("the file extension must be .ipa")
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("xtool-app-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try await decompress(ipa, root)
        return try Self.readExtractedIPA(root)
    }

    static func readExtractedIPA(_ root: URL) throws -> AppStoreIPAInfo {
        let payload = root.appendingPathComponent("Payload", isDirectory: true)
        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(
                at: payload,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw AppStoreUploadError.invalidArtifact("Payload directory is missing")
        }

        let apps = try entries.filter { entry in
            let values = try entry.resourceValues(forKeys: [.isDirectoryKey])
            return values.isDirectory == true && entry.pathExtension.lowercased() == "app"
        }
        guard apps.count == 1, let app = apps.first else {
            throw AppStoreUploadError.invalidArtifact("Payload must contain exactly one top-level .app bundle")
        }

        let plistURL = app.appendingPathComponent("Info.plist")
        let plistData: Data
        do {
            plistData = try Data(contentsOf: plistURL)
        } catch {
            throw AppStoreUploadError.invalidArtifact("the app Info.plist is missing")
        }

        let object = try PropertyListSerialization.propertyList(from: plistData, format: nil)
        guard let plist = object as? [String: Any] else {
            throw AppStoreUploadError.invalidArtifact("the app Info.plist is malformed")
        }

        let bundleIdentifier = try requiredString("CFBundleIdentifier", in: plist)
        let shortVersion = try requiredString("CFBundleShortVersionString", in: plist)
        let buildVersion = try requiredString("CFBundleVersion", in: plist)
        let platform = try platform(from: plist)

        return AppStoreIPAInfo(
            bundleIdentifier: bundleIdentifier,
            shortVersion: shortVersion,
            buildVersion: buildVersion,
            platform: platform
        )
    }

    private static func requiredString(_ key: String, in plist: [String: Any]) throws -> String {
        guard let value = plist[key] as? String,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw AppStoreUploadError.invalidArtifact("Info.plist is missing \(key)")
        }
        return value
    }

    private static func platform(from plist: [String: Any]) throws -> AppStoreIPAInfo.Platform {
        let values = plist["CFBundleSupportedPlatforms"] as? [String] ?? []
        if values.contains("iPhoneOS") { return .iOS }
        if values.contains("AppleTVOS") { return .tvOS }
        if values.contains("XROS") { return .visionOS }
        throw AppStoreUploadError.invalidArtifact("Info.plist has no supported App Store platform")
    }
}
