import Foundation
import Testing
@testable import XKit
@testable import XToolSupport

@Test func xcodeCloudArtifactFallbackAlwaysStaysInCurrentDirectory() {
    let cases: [(fileName: String?, artifactID: String)] = [
        ("../FORMA.ipa", "../x"),
        ("..\\FORMA.ipa", "..\\x"),
        ("/private/tmp/FORMA.ipa", "/absolute/x"),
        ("C:\\Windows\\FORMA.ipa", "C:\\absolute\\x"),
        ("FORMA\u{1B}[2J.ipa", "id\u{1B}]52;c;payload\u{07}/x"),
    ]
    let currentDirectory = URL(
        fileURLWithPath: FileManager.default.currentDirectoryPath,
        isDirectory: true
    ).standardizedFileURL

    for testCase in cases {
        let artifact = XcodeCloudArtifact(
            id: testCase.artifactID,
            fileType: "ARCHIVE_EXPORT",
            fileName: testCase.fileName,
            fileSize: 123,
            downloadURL: URL(string: "https://example.invalid/private")
        )
        let suggested = XcodeCloudDownloadCommand.suggestedFileName(for: artifact)
        let destination = URL(fileURLWithPath: suggested).standardizedFileURL

        #expect(!suggested.isEmpty)
        #expect(suggested != ".")
        #expect(suggested != "..")
        #expect(!suggested.contains("/"))
        #expect(!suggested.contains("\\"))
        #expect(!suggested.unicodeScalars.contains(where: XcodeCloudOutput.isTerminalControl))
        #expect(destination.deletingLastPathComponent() == currentDirectory)
    }
}

@Test func xcodeCloudTerminalOutputStripsSequencesAndNormalizesLines() {
    let hostile = "before\u{1B}]52;c;secret\u{07}after"
        + "\u{1B}[31mred\u{1B}[0m\r\nnext\tfield"
        + "\u{009B}2Jtail\u{0085}done"
    let sanitized = XcodeCloudOutput.terminalSafe(hostile)

    #expect(sanitized == "beforeafterred next fieldtaildone")
    #expect(!sanitized.contains("secret"))
    #expect(!sanitized.unicodeScalars.contains(where: XcodeCloudOutput.isTerminalControl))
}

@Test func xcodeCloudTerminalOutputHasABoundedLength() {
    let sanitized = XcodeCloudOutput.terminalSafe(String(repeating: "a", count: 600))

    #expect(sanitized.unicodeScalars.count == XcodeCloudOutput.defaultMaximumFieldScalars)
}
