import ArgumentParser
import Foundation
import XKit

struct XcodeCloudProductsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "products",
        abstract: "List Xcode Cloud products"
    )

    @Option(help: "Maximum products to return (1...200)")
    var limit = 200

    func run() async throws {
        let products = try await xcodeCloudAPI().listProducts(limit)
        guard !products.isEmpty else {
            print("No Xcode Cloud products found. Configure the first workflow in Xcode, then try again.")
            return
        }
        for product in products {
            print(XcodeCloudOutput.fields([
                product.id,
                product.name ?? "Unnamed",
                product.productType ?? "UNKNOWN",
            ]))
        }
    }
}

struct XcodeCloudWorkflowsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "workflows",
        abstract: "List workflows for an Xcode Cloud product"
    )

    @Argument(help: "Xcode Cloud product ID from `xtool xcode-cloud products`")
    var productID: String

    @Option(help: "Maximum workflows to return (1...200)")
    var limit = 200

    func run() async throws {
        let workflows = try await xcodeCloudAPI().listWorkflows(productID, limit)
        guard !workflows.isEmpty else {
            print("No Xcode Cloud workflows found for product \(XcodeCloudOutput.terminalSafe(productID)).")
            return
        }
        for workflow in workflows {
            let enabled = workflow.isEnabled.map { $0 ? "enabled" : "disabled" } ?? "unknown"
            let locked = workflow.isLockedForEditing == true ? "locked" : "editable"
            print(XcodeCloudOutput.fields([
                workflow.id,
                workflow.name ?? "Unnamed",
                enabled,
                locked,
            ]))
        }
    }
}

struct XcodeCloudRepositoriesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "repositories",
        abstract: "List primary and additional repositories for an Xcode Cloud product"
    )

    @Argument(help: "Xcode Cloud product ID from `xtool xcode-cloud products`")
    var productID: String

    @Option(help: "Maximum repositories of each kind to return (1...200)")
    var limit = 200

    func run() async throws {
        let repositories = try await xcodeCloudAPI().listRepositories(productID, limit)
        guard !repositories.isEmpty else {
            print("No repositories found for Xcode Cloud product \(XcodeCloudOutput.terminalSafe(productID)).")
            return
        }
        for repository in repositories {
            let name = [repository.ownerName, repository.repositoryName]
                .compactMap { $0 }
                .joined(separator: "/")
            print(XcodeCloudOutput.fields([
                repository.id,
                name.isEmpty ? "Unnamed" : name,
                repository.isPrimary ? "primary" : "additional",
            ]))
        }
    }
}

struct XcodeCloudGitReferencesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "git-references",
        abstract: "List branch and tag IDs accepted by `xtool xcode-cloud start`"
    )

    @Argument(help: "SCM repository ID from `xtool xcode-cloud repositories`")
    var repositoryID: String

    @Option(help: "Maximum Git references to return (1...200)")
    var limit = 200

    func run() async throws {
        let references = try await xcodeCloudAPI().listGitReferences(repositoryID, limit)
        guard !references.isEmpty else {
            print("No Git references found for repository \(XcodeCloudOutput.terminalSafe(repositoryID)).")
            return
        }
        for reference in references where reference.isDeleted != true {
            print(XcodeCloudOutput.fields([
                reference.id,
                reference.canonicalName ?? reference.name ?? "Unnamed",
                reference.kind ?? "UNKNOWN",
            ]))
        }
    }
}

struct XcodeCloudBuildsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "builds",
        abstract: "List recent build runs for an Xcode Cloud workflow"
    )

    @Argument(help: "Xcode Cloud workflow ID from `xtool xcode-cloud workflows`")
    var workflowID: String

    @Option(help: "Maximum build runs to return (1...200)")
    var limit = 20

    func run() async throws {
        let builds = try await xcodeCloudAPI().listBuilds(workflowID, limit)
        guard !builds.isEmpty else {
            print("No Xcode Cloud build runs found for workflow \(XcodeCloudOutput.terminalSafe(workflowID)).")
            return
        }
        for build in builds {
            print(XcodeCloudOutput.describe(build))
        }
    }
}

struct XcodeCloudStatusCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Read the current status of an Xcode Cloud build run"
    )

    @Argument(help: "Xcode Cloud build run ID")
    var buildRunID: String

    func run() async throws {
        let build = try await xcodeCloudAPI().getBuild(buildRunID)
        print(XcodeCloudOutput.describe(build))
        if let sha = build.sourceCommit?.sha {
            print(XcodeCloudOutput.labeled("Commit", value: sha))
        }
        if let message = build.sourceCommit?.message, !message.isEmpty {
            print(XcodeCloudOutput.labeled("Message", value: message))
        }
        if let startedDate = build.startedDate {
            print(XcodeCloudOutput.labeled("Started", value: startedDate))
        }
        if let finishedDate = build.finishedDate {
            print(XcodeCloudOutput.labeled("Finished", value: finishedDate))
        }
        if let cancelReason = build.cancelReason {
            print(XcodeCloudOutput.labeled("Cancel reason", value: cancelReason))
        }
    }
}

struct XcodeCloudStartCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "start",
        abstract: "Start an Xcode Cloud build for a workflow and Git reference"
    )

    @Argument(help: "Xcode Cloud workflow ID")
    var workflowID: String

    @Option(
        name: .customLong("git-reference"),
        help: "SCM Git reference ID (scmGitReferences), not a branch name"
    )
    var gitReferenceID: String

    @Flag(help: "Request a clean build instead of inheriting the workflow default")
    var clean = false

    func run() async throws {
        let build = try await xcodeCloudAPI().startBuild(
            workflowID,
            gitReferenceID,
            clean ? true : nil
        )
        print("Started Xcode Cloud build.")
        print(XcodeCloudOutput.describe(build))
    }
}

struct XcodeCloudArtifactsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "artifacts",
        abstract: "List artifacts produced by every action in an Xcode Cloud build run"
    )

    @Argument(help: "Xcode Cloud build run ID")
    var buildRunID: String

    func run() async throws {
        let artifacts = try await xcodeCloudAPI().listArtifacts(buildRunID)
        guard !artifacts.isEmpty else {
            print("No artifacts found for Xcode Cloud build run \(XcodeCloudOutput.terminalSafe(buildRunID)).")
            return
        }
        for artifact in artifacts {
            let size = artifact.fileSize.map(String.init) ?? "unknown-size"
            print(XcodeCloudOutput.fields([
                artifact.id,
                artifact.fileName ?? "Unnamed",
                artifact.fileType ?? "UNKNOWN",
                size,
                artifact.actionName ?? artifact.actionID ?? "Unknown action",
            ]))
        }
    }
}

struct XcodeCloudDownloadCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "download",
        abstract: "Download an Xcode Cloud artifact without exposing its temporary URL"
    )

    @Argument(help: "Xcode Cloud artifact ID from `xtool xcode-cloud artifacts`")
    var artifactID: String

    @Option(help: "Output file path (defaults to Apple's artifact filename)")
    var output: String?

    func run() async throws {
        let artifact = try await xcodeCloudAPI().getArtifact(artifactID)
        let outputPath = output ?? Self.suggestedFileName(for: artifact)
        let destination = URL(fileURLWithPath: outputPath).standardizedFileURL
        print("Downloading \(XcodeCloudOutput.terminalSafe(artifact.fileName ?? artifact.id))...")
        let saved = try await XcodeCloudArtifactDownloader.live().download(artifact, destination)
        print("Saved artifact to \(XcodeCloudOutput.terminalSafe(saved.path))")
    }

    static func suggestedFileName(for artifact: XcodeCloudArtifact) -> String {
        guard let fileName = artifact.fileName?.trimmingCharacters(in: .whitespacesAndNewlines),
              isSafeFileName(fileName)
        else {
            return fallbackFileName(for: artifact.id)
        }
        return fileName
    }

    static func fallbackFileName(for remoteArtifactID: String) -> String {
        let terminalSafeID = XcodeCloudOutput.terminalSafe(remoteArtifactID, maximumScalars: 64)
        var stem = ""
        var previouslyInsertedSeparator = false

        for scalar in terminalSafeID.unicodeScalars {
            let value = scalar.value
            let isASCIILetter = (65...90).contains(value) || (97...122).contains(value)
            let isASCIIDigit = (48...57).contains(value)
            if isASCIILetter || isASCIIDigit || scalar == "-" || scalar == "_" {
                stem.unicodeScalars.append(scalar)
                previouslyInsertedSeparator = false
            } else if !stem.isEmpty, !previouslyInsertedSeparator {
                stem.append("-")
                previouslyInsertedSeparator = true
            }
        }

        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: "-_")).lowercased()
        guard !stem.isEmpty else {
            return "xcode-cloud-artifact.artifact"
        }
        if windowsReservedFileNames.contains(stem.uppercased()) {
            stem = "artifact-\(stem)"
        }
        return "\(stem).artifact"
    }

    private static func isSafeFileName(_ fileName: String) -> Bool {
        guard !fileName.isEmpty,
              fileName != ".",
              fileName != "..",
              !fileName.unicodeScalars.contains(where: XcodeCloudOutput.isTerminalControl),
              fileName.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:")) == nil
        else {
            return false
        }
        return URL(fileURLWithPath: fileName).lastPathComponent == fileName
    }

    private static let windowsReservedFileNames: Set<String> = [
        "CON", "PRN", "AUX", "NUL",
        "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
    ]
}

struct XcodeCloudCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "xcode-cloud",
        abstract: "Inspect and start Xcode Cloud builds through the App Store Connect API",
        subcommands: [
            XcodeCloudProductsCommand.self,
            XcodeCloudWorkflowsCommand.self,
            XcodeCloudRepositoriesCommand.self,
            XcodeCloudGitReferencesCommand.self,
            XcodeCloudBuildsCommand.self,
            XcodeCloudStatusCommand.self,
            XcodeCloudStartCommand.self,
            XcodeCloudArtifactsCommand.self,
            XcodeCloudDownloadCommand.self,
        ]
    )
}

enum XcodeCloudOutput {
    static let defaultMaximumFieldScalars = 512

    static func fields(_ values: [String]) -> String {
        values.map { terminalSafe($0) }.joined(separator: "\t")
    }

    static func labeled(_ label: String, value: String) -> String {
        "\(label): \(terminalSafe(value))"
    }

    static func describe(_ build: XcodeCloudBuildRun) -> String {
        let number = build.number.map { "#\($0)" } ?? "#?"
        let progress = build.executionProgress ?? "UNKNOWN"
        let completion = build.completionStatus ?? "-"
        let created = build.createdDate ?? "unknown-date"
        return fields([build.id, number, progress, completion, created])
    }

    static func terminalSafe(
        _ value: String,
        maximumScalars: Int = defaultMaximumFieldScalars
    ) -> String {
        guard maximumScalars > 0 else {
            return ""
        }

        let scalars = Array(value.unicodeScalars)
        var result = ""
        var resultScalarCount = 0
        var index = 0

        while index < scalars.count, resultScalarCount < maximumScalars {
            let scalar = scalars[index]
            switch scalar.value {
            case 0x09, 0x0A, 0x0D:
                if result.last != " " {
                    result.append(" ")
                    resultScalarCount += 1
                }
                index += 1
            case 0x1B:
                index = endOfEscapeSequence(startingAt: index, in: scalars)
            case 0x9B:
                index = endOfControlSequence(startingAt: index + 1, in: scalars)
            case 0x90, 0x98, 0x9D, 0x9E, 0x9F:
                index = endOfControlString(startingAt: index + 1, in: scalars)
            case 0x00...0x1F, 0x7F...0x9F:
                index += 1
            default:
                result.unicodeScalars.append(scalar)
                resultScalarCount += 1
                index += 1
            }
        }
        return result
    }

    static func isTerminalControl(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return value <= 0x1F || (0x7F...0x9F).contains(value)
    }

    private static func endOfEscapeSequence(
        startingAt index: Int,
        in scalars: [Unicode.Scalar]
    ) -> Int {
        let nextIndex = index + 1
        guard nextIndex < scalars.count else {
            return scalars.count
        }

        switch scalars[nextIndex].value {
        case 0x5B:
            return endOfControlSequence(startingAt: nextIndex + 1, in: scalars)
        case 0x50, 0x58, 0x5D, 0x5E, 0x5F:
            return endOfControlString(startingAt: nextIndex + 1, in: scalars)
        case 0x20...0x2F:
            return endOfEscapeWithIntermediates(startingAt: nextIndex + 1, in: scalars)
        case 0x30...0x7E:
            return nextIndex + 1
        default:
            return nextIndex
        }
    }

    private static func endOfEscapeWithIntermediates(
        startingAt index: Int,
        in scalars: [Unicode.Scalar]
    ) -> Int {
        var index = index
        while index < scalars.count, (0x20...0x2F).contains(scalars[index].value) {
            index += 1
        }
        if index < scalars.count, (0x30...0x7E).contains(scalars[index].value) {
            index += 1
        }
        return index
    }

    private static func endOfControlSequence(
        startingAt index: Int,
        in scalars: [Unicode.Scalar]
    ) -> Int {
        var index = index
        while index < scalars.count {
            let value = scalars[index].value
            index += 1
            if (0x40...0x7E).contains(value) {
                break
            }
        }
        return index
    }

    private static func endOfControlString(
        startingAt index: Int,
        in scalars: [Unicode.Scalar]
    ) -> Int {
        var index = index
        while index < scalars.count {
            let value = scalars[index].value
            if value == 0x07 || value == 0x9C {
                return index + 1
            }
            if value == 0x1B,
               index + 1 < scalars.count,
               scalars[index + 1].value == 0x5C {
                return index + 2
            }
            index += 1
        }
        return scalars.count
    }
}

private func xcodeCloudAPI() throws -> XcodeCloudAPI {
    guard let auth = try AuthToken.savedIfPresent(),
          case .appStoreConnect(let key) = auth
    else {
        throw Console.Error(
            "Xcode Cloud operations require an App Store Connect API key. "
                + "Run `xtool auth login --mode key` first."
        )
    }
    return .live(key: ASCKey(id: key.id, issuerID: key.issuerID, pem: key.pem))
}
