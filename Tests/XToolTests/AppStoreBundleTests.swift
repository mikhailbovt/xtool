import Foundation
import Dependencies
import Testing
import XKit
@testable import PackLib
@testable import XToolSupport

@Test func darwinSDKMetadataReadsShippedFactsAndOrigin() throws {
    let fixture = try SDKFixture()
    defer { fixture.remove() }

    let metadata = try DarwinSDKMetadata.load(
        sdkRoot: fixture.sdkRoot,
        environment: ["XTOOL_BUILD_MACHINE_OS_BUILD": "24G90"]
    )

    #expect(metadata.platformName == "iphoneos")
    #expect(metadata.platformVersion == "26.5")
    #expect(metadata.platformBuild == "23F81a")
    #expect(metadata.sdkName == "iphoneos26.5")
    #expect(metadata.sdkBuild == "23F81a")
    #expect(metadata.compiler == "com.apple.compilers.llvm.clang.1_0")
    #expect(metadata.xcode == "2650")
    #expect(metadata.xcodeBuild == "17F90")
    #expect(metadata.buildMachineOSBuild == "24G90")
    #expect(metadata.infoPlistEntries["DTPlatformVersion"] == "26.5")
    #expect(metadata.infoPlistEntries["DTSDKBuild"] == "23F81a")
}

@Test func darwinSDKMetadataParsesSwiftSDKConfiguration() {
    let configuration = """
    sdkRootPath: /opt/swift/darwin.artifactbundle/Developer/SDKs/iPhoneOS26.5.sdk
    swiftResourcesPath: /opt/swift/resources
    """
    #expect(
        DarwinSDKMetadata.parseSDKRootPath(configuration: configuration)
            == "/opt/swift/darwin.artifactbundle/Developer/SDKs/iPhoneOS26.5.sdk"
    )
    #expect(DarwinSDKMetadata.xcodeVersionCode("16.4") == "1640")
    #expect(DarwinSDKMetadata.xcodeVersionCode("16.4.1") == "1641")
    #expect(DarwinSDKMetadata.xcodeVersionCode("not-a-version") == nil)
}

@Test func machOBuildVersionReaderReadsIOSSDKStamp() throws {
    let versions = try MachOBuildVersionReader.read(from: makeMachO(minimumOS: (17, 0, 0), sdk: (26, 5, 0)))
    #expect(versions == [MachOBuildVersion(platform: .iOS, minimumOS: "17.0", sdk: "26.5")])
}

@Test func plannerMergesActoolPartialInfoAfterUserInfo() async throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("xtool-plist-fixture-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let userInfo = root.appendingPathComponent("Info.plist")
    let assetInfo = root.appendingPathComponent("asset-info.plist")
    try PropertyListSerialization.data(
        fromPropertyList: ["CFBundleDisplayName": "Fixture", "Shared": "user"],
        format: .xml,
        options: 0
    ).write(to: userInfo)
    try PropertyListSerialization.data(
        fromPropertyList: [
            "CFBundleIcons": ["CFBundlePrimaryIcon": ["CFBundleIconName": "AppIcon"]],
            "Shared": "actool",
        ],
        format: .xml,
        options: 0
    ).write(to: assetInfo)

    let merged = try await Planner.mergingInfoPlists(
        at: [userInfo.path, assetInfo.path],
        into: ["Generated": "base"]
    )
    #expect(merged["Generated"] as? String == "base")
    #expect(merged["CFBundleDisplayName"] as? String == "Fixture")
    #expect(merged["Shared"] as? String == "actool")
    #expect(merged["CFBundleIcons"] != nil)
}

@Test func packSchemaSupportsActoolOutputDirectoryAndLegacyCatalogFile() throws {
    let directorySchema = try PackSchema(validating: .init(
        version: .v1,
        bundleID: "com.example.fixture",
        compiledAssetsDirectoryPath: "AppStoreAssets/compiled",
        compiledAssetInfoPath: "AppStoreAssets/asset-info.plist"
    ))
    #expect(directorySchema.compiledAssetsDirectoryPath == "AppStoreAssets/compiled")
    #expect(directorySchema.compiledAssetsPath == nil)

    let legacySchema = try PackSchema(validating: .init(
        version: .v1,
        bundleID: "com.example.fixture",
        compiledAssetsPath: "AppStoreAssets/Assets.car",
        compiledAssetInfoPath: "AppStoreAssets/asset-info.plist"
    ))
    #expect(legacySchema.compiledAssetsPath == "AppStoreAssets/Assets.car")
    #expect(legacySchema.compiledAssetsDirectoryPath == nil)

    #expect(throws: (any Error).self) {
        try PackSchema(validating: .init(
            version: .v1,
            bundleID: "com.example.fixture",
            compiledAssetsPath: "AppStoreAssets/Assets.car",
            compiledAssetsDirectoryPath: "AppStoreAssets/compiled"
        ))
    }
}

@Test func compiledAssetCatalogCopiesCatalogAndGeneratedIcons() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("xtool-assets-fixture-\(UUID().uuidString)", isDirectory: true)
    let source = root.appendingPathComponent("compiled", isDirectory: true)
    let destination = root.appendingPathComponent("Fixture.app", isDirectory: true)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let catalog = Data("BOMStore-fixture".utf8)
    let icon = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x01])
    try catalog.write(to: source.appendingPathComponent("Assets.car"))
    try icon.write(to: source.appendingPathComponent("AppIcon60x60@2x.png"))
    try icon.write(to: source.appendingPathComponent("AppIcon76x76@2x~ipad.png"))

    try CompiledAssetCatalog.copyOutput(from: source, to: destination)

    #expect(try Data(contentsOf: destination.appendingPathComponent("Assets.car")) == catalog)
    #expect(try Data(contentsOf: destination.appendingPathComponent("AppIcon60x60@2x.png")) == icon)
    #expect(try Data(contentsOf: destination.appendingPathComponent("AppIcon76x76@2x~ipad.png")) == icon)
}

@Test func compiledAssetCatalogRejectsDirtyOutputBeforeCopying() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("xtool-assets-dirty-fixture-\(UUID().uuidString)", isDirectory: true)
    let source = root.appendingPathComponent("compiled", isDirectory: true)
    let destination = root.appendingPathComponent("Fixture.app", isDirectory: true)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    try Data("BOMStore-fixture".utf8).write(to: source.appendingPathComponent("Assets.car"))
    try Data("not an actool resource".utf8).write(to: source.appendingPathComponent("notes.txt"))

    #expect(throws: (any Error).self) {
        try CompiledAssetCatalog.copyOutput(from: source, to: destination)
    }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
}

@Test func appStoreValidatorAcceptsShapedBundleAndWarnsForUnavailableProvenance() throws {
    let app = try makeAppFixture(
        machOSDK: (26, 5, 0),
        plistSDK: "26.5",
        plistMinimumOS: "17.0",
        includeAssets: true
    )
    defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }

    let report = AppStoreBundleValidator.validate(appAt: app)
    #expect(report.isValid)
    #expect(report.errors.isEmpty)
    #expect(report.warnings.contains { $0.code == "plist.DTXcode" })
    #expect(report.warnings.contains { $0.code == "signing.profile-missing" })
}

@Test func appStoreUploadValidatorRequiresSigningArtifacts() throws {
    let app = try makeAppFixture(
        machOSDK: (26, 5, 0),
        plistSDK: "26.5",
        plistMinimumOS: "17.0",
        includeAssets: true
    )
    defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }

    var report = AppStoreBundleValidator.validate(appAt: app, mode: .upload)
    #expect(report.errors.contains { $0.code == "signing.profile-missing" })
    #expect(report.errors.contains { $0.code == "signing.code-resources-missing" })

    try Data("profile".utf8).write(to: app.appendingPathComponent("embedded.mobileprovision"))
    let signatureDirectory = app.appendingPathComponent("_CodeSignature", isDirectory: true)
    try FileManager.default.createDirectory(at: signatureDirectory, withIntermediateDirectories: true)
    try Data("resources".utf8).write(to: signatureDirectory.appendingPathComponent("CodeResources"))

    report = AppStoreBundleValidator.validate(appAt: app, mode: .upload)
    #expect(report.isValid)
}

@Test func appStoreArtifactValidatorExtractsExactlyOneApplication() async throws {
    let app = try makeAppFixture(
        machOSDK: (26, 5, 0),
        plistSDK: "26.5",
        plistMinimumOS: "17.0",
        includeAssets: true
    )
    let root = app.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: root) }
    try addSigningArtifacts(to: app)

    let ipa = root.appendingPathComponent("Fixture.ipa")
    try Data("fixture archive".utf8).write(to: ipa)

    let report = try await withDependencies {
        $0.zipCompressor = ZIPCompressor(
            compress: { directory, _ in directory },
            decompress: { _, destination, _ in
                let payload = destination.appendingPathComponent("Payload", isDirectory: true)
                try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
                try FileManager.default.copyItem(
                    at: app,
                    to: payload.appendingPathComponent(app.lastPathComponent, isDirectory: true)
                )
            }
        )
    } operation: {
        try await AppStoreArtifactValidator.validate(artifactAt: ipa, mode: .bundle)
    }

    #expect(report.isValid)
}

@Test func appStoreArtifactValidatorRejectsMalformedEmbeddedProfile() async throws {
    let app = try makeAppFixture(
        machOSDK: (26, 5, 0),
        plistSDK: "26.5",
        plistMinimumOS: "17.0",
        includeAssets: true
    )
    defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
    try addSigningArtifacts(to: app)

    let report = try await AppStoreArtifactValidator.validate(artifactAt: app)
    #expect(report.errors.contains { $0.code == "signing.profile-malformed" })
}

@Test func appStoreValidatorRejectsMissingAssetsAndIncorrectSDKStamp() throws {
    let app = try makeAppFixture(
        machOSDK: (17, 0, 0),
        plistSDK: "26.5",
        plistMinimumOS: "16.0",
        includeAssets: false
    )
    defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }

    let report = AppStoreBundleValidator.validate(appAt: app)
    #expect(!report.isValid)
    #expect(report.errors.contains { $0.code == "assets.compiled-catalog" })
    #expect(report.errors.contains { $0.code == "macho.sdk-mismatch" })
    #expect(report.errors.contains { $0.code == "macho.minimum-os-mismatch" })
}

private struct SDKFixture {
    let root: URL
    let sdkRoot: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("xtool-sdk-fixture-\(UUID().uuidString)", isDirectory: true)
        sdkRoot = root.appendingPathComponent(
            "Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS26.5.sdk",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: sdkRoot.appendingPathComponent("System/Library/CoreServices", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Data("{}".utf8).write(to: root.appendingPathComponent("swift-sdk.json"))

        let settings: [String: Any] = [
            "Version": "26.5",
            "CanonicalName": "iphoneos26.5",
            "DefaultProperties": [
                "PLATFORM_NAME": "iphoneos",
                "DEFAULT_COMPILER": "com.apple.compilers.llvm.clang.1_0",
            ],
        ]
        try JSONSerialization.data(withJSONObject: settings)
            .write(to: sdkRoot.appendingPathComponent("SDKSettings.json"))

        let systemVersion: [String: Any] = ["ProductBuildVersion": "23F81a"]
        try PropertyListSerialization.data(fromPropertyList: systemVersion, format: .xml, options: 0)
            .write(to: sdkRoot.appendingPathComponent("System/Library/CoreServices/SystemVersion.plist"))

        let origin = DarwinSDKMetadata.Origin(xcode: "2650", xcodeBuild: "17F90")
        try JSONEncoder().encode(origin)
            .write(to: root.appendingPathComponent(DarwinSDKMetadata.originMetadataFilename))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private func makeAppFixture(
    machOSDK: (UInt32, UInt32, UInt32),
    plistSDK: String,
    plistMinimumOS: String,
    includeAssets: Bool
) throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("xtool-app-fixture-\(UUID().uuidString)", isDirectory: true)
    let app = root.appendingPathComponent("Fixture.app", isDirectory: true)
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)

    let info: [String: Any] = [
        "CFBundlePackageType": "APPL",
        "CFBundleIdentifier": "com.example.fixture",
        "CFBundleExecutable": "Fixture",
        "CFBundleVersion": "1",
        "CFBundleShortVersionString": "1.0.0",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "CFBundleIconName": "AppIcon",
        "LSRequiresIPhoneOS": true,
        "UIDeviceFamily": [1, 2],
        "MinimumOSVersion": plistMinimumOS,
        "DTPlatformName": "iphoneos",
        "DTPlatformVersion": plistSDK,
        "DTPlatformBuild": "23F81a",
        "DTSDKName": "iphoneos\(plistSDK)",
        "DTSDKBuild": "23F81a",
    ]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: app.appendingPathComponent("Info.plist"))
    try makeMachO(minimumOS: (17, 0, 0), sdk: machOSDK)
        .write(to: app.appendingPathComponent("Fixture"))
    if includeAssets {
        try Data("BOMStore-fixture".utf8).write(to: app.appendingPathComponent("Assets.car"))
    }
    return app
}

private func addSigningArtifacts(to app: URL) throws {
    try Data("profile".utf8).write(to: app.appendingPathComponent("embedded.mobileprovision"))
    let signatureDirectory = app.appendingPathComponent("_CodeSignature", isDirectory: true)
    try FileManager.default.createDirectory(at: signatureDirectory, withIntermediateDirectories: true)
    try Data("resources".utf8).write(to: signatureDirectory.appendingPathComponent("CodeResources"))
}

private func makeMachO(
    minimumOS: (UInt32, UInt32, UInt32),
    sdk: (UInt32, UInt32, UInt32)
) -> Data {
    var data = Data()
    data.appendLE(0xfeedfacf) // MH_MAGIC_64
    data.appendLE(0x0100000c) // CPU_TYPE_ARM64
    data.appendLE(0)
    data.appendLE(2) // MH_EXECUTE
    data.appendLE(1) // ncmds
    data.appendLE(24) // sizeofcmds
    data.appendLE(0) // flags
    data.appendLE(0) // reserved
    data.appendLE(0x32) // LC_BUILD_VERSION
    data.appendLE(24)
    data.appendLE(2) // PLATFORM_IOS
    data.appendLE(packVersion(minimumOS))
    data.appendLE(packVersion(sdk))
    data.appendLE(0) // ntools
    return data
}

private func packVersion(_ version: (UInt32, UInt32, UInt32)) -> UInt32 {
    (version.0 << 16) | (version.1 << 8) | version.2
}

private extension Data {
    mutating func appendLE(_ value: UInt32) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
