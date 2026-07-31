import Foundation
import Testing
@testable import XKit
@testable import XToolSupport

@Test func xcodeCloudUsesOfficialProductWorkflowAndBuildEndpoints() async throws {
    let recorder = XcodeCloudRequestRecorder()
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    let products = try await api.listProducts(12)
    let workflows = try await api.listWorkflows("product-1", 13)
    let builds = try await api.listBuilds("workflow-1", 14)
    let status = try await api.getBuild("run-1")

    #expect(products == [
        .init(id: "product-1", name: "FORMA", createdDate: "2026-07-31T10:00:00Z", productType: "APP"),
    ])
    #expect(workflows == [
        .init(
            id: "workflow-1",
            name: "Release",
            description: "Archive and distribute",
            isEnabled: true,
            isLockedForEditing: false,
            clean: true,
            lastModifiedDate: "2026-07-31T11:00:00Z"
        ),
    ])
    #expect(builds.first?.id == "run-1")
    #expect(builds.first?.executionProgress == "COMPLETE")
    #expect(builds.first?.completionStatus == "SUCCEEDED")
    #expect(status.sourceCommit?.sha == "abc123")

    let requests = await recorder.requests
    #expect(requests.map(\.method) == [.get, .get, .get, .get])
    #expect(requests.map(\.path) == [
        "/v1/ciProducts",
        "/v1/ciProducts/product-1/workflows",
        "/v1/ciWorkflows/workflow-1/buildRuns",
        "/v1/ciBuildRuns/run-1",
    ])
    #expect(requests[0].queryItems.contains(.init(name: "limit", value: "12")))
    #expect(requests[1].queryItems.contains(.init(name: "limit", value: "13")))
    #expect(requests[2].queryItems.contains(.init(name: "sort", value: "-number")))
    #expect(requests[2].queryItems.contains(.init(name: "limit", value: "14")))
    #expect(requests[2].queryItems.contains(.init(name: "include", value: "sourceBranchOrTag")))
}

@Test func xcodeCloudStartBuildMatchesAppleCreateRequestSchema() async throws {
    let recorder = XcodeCloudRequestRecorder()
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    let build = try await api.startBuild("workflow-1", "git-ref-1", true)
    #expect(build.id == "run-1")

    let request = try #require(await recorder.requests.first { $0.method == .post })
    #expect(request.method == .post)
    #expect(request.path == "/v1/ciBuildRuns")
    let body = try #require(request.body)
    let root = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    let data = try #require(root["data"] as? [String: Any])
    #expect(data["type"] as? String == "ciBuildRuns")
    let attributes = try #require(data["attributes"] as? [String: Any])
    #expect(attributes["clean"] as? Bool == true)
    let relationships = try #require(data["relationships"] as? [String: Any])
    let workflow = try relationshipData(named: "workflow", in: relationships)
    #expect(workflow["type"] as? String == "ciWorkflows")
    #expect(workflow["id"] as? String == "workflow-1")
    let gitReference = try relationshipData(named: "sourceBranchOrTag", in: relationships)
    #expect(gitReference["type"] as? String == "scmGitReferences")
    #expect(gitReference["id"] as? String == "git-ref-1")
}

@Test func xcodeCloudReportsCandidateWithoutClaimingALostPostCreatedIt() async throws {
    let recorder = LostStartRequestRecorder(revealAcceptedBuild: true)
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    await #expect(throws: XcodeCloudError.startOutcomeUnknown(
        workflowID: "workflow-1",
        gitReferenceID: "git-ref-1",
        candidateBuildRunIDs: ["run-recovered"]
    )) {
        _ = try await api.startBuild("workflow-1", "git-ref-1", true)
    }
    #expect(await recorder.postCount == 1)
}

@Test func xcodeCloudNeverRetriesAnAmbiguousStartWhenNoUniqueRunIsVisible() async throws {
    let recorder = LostStartRequestRecorder(revealAcceptedBuild: false)
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    await #expect(throws: XcodeCloudError.startOutcomeUnknown(
        workflowID: "workflow-1",
        gitReferenceID: "git-ref-1",
        candidateBuildRunIDs: []
    )) {
        _ = try await api.startBuild("workflow-1", "git-ref-1", true)
    }
    #expect(await recorder.postCount == 1)
}

@Test func xcodeCloudTreatsMalformedSuccessfulStartResponseAsUnknown() async throws {
    let recorder = AmbiguousStartRequestRecorder(postOutcome: .malformedSuccessfulResponse)
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    await #expect(throws: XcodeCloudError.startOutcomeUnknown(
        workflowID: "workflow-1",
        gitReferenceID: "git-ref-1",
        candidateBuildRunIDs: []
    )) {
        _ = try await api.startBuild("workflow-1", "git-ref-1", true)
    }
    #expect(await recorder.postCount == 1)
}

@Test func xcodeCloudTreatsCancelledStartResponseAsUnknown() async throws {
    let recorder = AmbiguousStartRequestRecorder(postOutcome: .cancellation)
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    await #expect(throws: XcodeCloudError.startOutcomeUnknown(
        workflowID: "workflow-1",
        gitReferenceID: "git-ref-1",
        candidateBuildRunIDs: []
    )) {
        _ = try await api.startBuild("workflow-1", "git-ref-1", true)
    }
    #expect(await recorder.postCount == 1)
}

@Test func xcodeCloudDiscoversRepositoryAndGitReferenceIDsForManualBuilds() async throws {
    let recorder = XcodeCloudRequestRecorder()
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    let repositories = try await api.listRepositories("product-1", 25)
    let references = try await api.listGitReferences("repository-1", 30)

    #expect(repositories.map(\.id) == ["repository-1", "repository-2"])
    #expect(repositories.map(\.isPrimary) == [true, false])
    #expect(references == [
        .init(
            id: "reference-main",
            name: "main",
            canonicalName: "refs/heads/main",
            kind: "BRANCH",
            isDeleted: false
        ),
    ])

    let requests = await recorder.requests
    #expect(requests.map(\.path) == [
        "/v1/ciProducts/product-1/primaryRepositories",
        "/v1/ciProducts/product-1/additionalRepositories",
        "/v1/scmRepositories/repository-1/gitReferences",
    ])
    #expect(requests[0].queryItems.contains(.init(name: "limit", value: "25")))
    #expect(requests[2].queryItems.contains(.init(name: "limit", value: "30")))
}

@Test func xcodeCloudStartBuildOmitsCleanWhenNotRequested() throws {
    let body = try XcodeCloudWire.startBuildJSON(
        workflowID: "workflow-1",
        gitReferenceID: "git-ref-1",
        clean: nil
    )
    let root = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    let data = try #require(root["data"] as? [String: Any])
    #expect(data["attributes"] == nil)
}

@Test func xcodeCloudListsArtifactsAcrossBuildActionsWithoutLeakingDownloadURLs() async throws {
    let recorder = XcodeCloudRequestRecorder()
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    let artifacts = try await api.listArtifacts("run-1")
    #expect(artifacts.count == 2)
    #expect(artifacts[0].id == "artifact-archive")
    #expect(artifacts[0].actionID == "action-archive")
    #expect(artifacts[0].actionName == "Archive")
    #expect(artifacts[1].id == "artifact-log")
    #expect(artifacts[1].actionID == "action-test")
    #expect(artifacts[1].actionName == "Test")

    let requests = await recorder.requests
    #expect(requests.map(\.path) == [
        "/v1/ciBuildRuns/run-1/actions",
        "/v1/ciBuildActions/action-archive/artifacts",
        "/v1/ciBuildActions/action-test/artifacts",
    ])
}

@Test func xcodeCloudRejectsInvalidLimitsAndEmptyIdentifiersBeforeRequesting() async throws {
    let recorder = XcodeCloudRequestRecorder()
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    await #expect(throws: XcodeCloudError.invalidLimit(0)) {
        _ = try await api.listProducts(0)
    }
    await #expect(throws: XcodeCloudError.invalidIdentifier("workflow")) {
        _ = try await api.listBuilds("  ", 10)
    }
    #expect(await recorder.requests.isEmpty)
}

@Test func xcodeCloudRejectsPathSeparatorsAndPreEncodedIdentifiersBeforeTransport() async throws {
    let recorder = XcodeCloudRequestRecorder()
    let api = XcodeCloudAPI.client(executor: .init { request in
        try await recorder.respond(to: request)
    })

    for identifier in ["workflow/child", "workflow%2Fchild", "workflow child", "../workflow"] {
        await #expect(throws: XcodeCloudError.self) {
            _ = try await api.getBuild(identifier)
        }
    }
    #expect(await recorder.requests.isEmpty)
}

@Test func xcodeCloudFollowsTrustedPaginationAndPreservesPageOrder() async throws {
    let recorder = XcodeCloudPaginationRecorder(
        nextLink: "https://api.appstoreconnect.apple.com/v1/ciProducts?cursor=page-2&limit=2"
    )
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    let products = try await api.listProducts(2)

    #expect(products.map(\.id) == ["product-page-1", "product-page-2"])
    let requests = await recorder.requests
    #expect(requests.count == 2)
    #expect(requests[1].path == "/v1/ciProducts")
    #expect(requests[1].queryItems.contains(.init(name: "cursor", value: "page-2")))
    #expect(requests[1].queryItems.contains(.init(name: "limit", value: "2")))
}

@Test func xcodeCloudPaginationNeverReturnsMoreThanTheRequestedLimit() async throws {
    let recorder = XcodeCloudPaginationRecorder(
        nextLink: "https://api.appstoreconnect.apple.com/v1/ciProducts?cursor=page-2&limit=1",
        firstPageIDs: ["product-page-1", "product-overflow"]
    )
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    let products = try await api.listProducts(1)

    #expect(products.map(\.id) == ["product-page-1"])
    #expect(await recorder.requests.count == 1)
}

@Test func xcodeCloudRepositoryLimitUsesPrimaryRepositoriesFirst() async throws {
    let recorder = XcodeCloudRequestRecorder()
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    let repositories = try await api.listRepositories("product-1", 1)

    #expect(repositories.map(\.id) == ["repository-1"])
    #expect(await recorder.requests.map(\.path) == [
        "/v1/ciProducts/product-1/primaryRepositories",
    ])
}

@Test func xcodeCloudRejectsUntrustedPaginationBeforeSendingARequest() async throws {
    let untrustedLinks = [
        "http://api.appstoreconnect.apple.com/v1/ciProducts?cursor=page-2",
        "https://api.appstoreconnect.apple.com.evil.example/v1/ciProducts?cursor=page-2",
    ]

    for nextLink in untrustedLinks {
        let recorder = XcodeCloudPaginationRecorder(nextLink: nextLink)
        let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

        await #expect(throws: XcodeCloudError.invalidPagination(
            "Apple returned an untrusted next-page URL"
        )) {
            _ = try await api.listProducts(2)
        }
        #expect(await recorder.requests.count == 1)
    }
}

@Test func xcodeCloudRejectsCyclicPaginationWithoutRepeatingTheRequest() async throws {
    let firstPage = "https://api.appstoreconnect.apple.com/v1/ciProducts"
        + "?fields%5BciProducts%5D=name%2CcreatedDate%2CproductType&limit=2"
    let recorder = XcodeCloudPaginationRecorder(nextLink: firstPage)
    let api = XcodeCloudAPI.client(executor: .init { try await recorder.respond(to: $0) })

    await #expect(throws: XcodeCloudError.invalidPagination(
        "Apple returned a cyclic next-page link"
    )) {
        _ = try await api.listProducts(2)
    }
    #expect(await recorder.requests.count == 1)
}

@Test func xcodeCloudArtifactFilenameRejectsPathTraversal() {
    let normal = sampleArtifact(fileName: "FORMA.xcarchive.zip")
    let slash = sampleArtifact(fileName: "../FORMA.ipa")
    let backslash = sampleArtifact(fileName: "..\\FORMA.ipa")
    let blank = sampleArtifact(fileName: "  ")

    #expect(XcodeCloudDownloadCommand.suggestedFileName(for: normal) == "FORMA.xcarchive.zip")
    #expect(XcodeCloudDownloadCommand.suggestedFileName(for: slash) == "artifact-1.artifact")
    #expect(XcodeCloudDownloadCommand.suggestedFileName(for: backslash) == "artifact-1.artifact")
    #expect(XcodeCloudDownloadCommand.suggestedFileName(for: blank) == "artifact-1.artifact")
}

private func relationshipData(
    named name: String,
    in relationships: [String: Any]
) throws -> [String: Any] {
    let relationship = try #require(relationships[name] as? [String: Any])
    return try #require(relationship["data"] as? [String: Any])
}

private func sampleArtifact(fileName: String?) -> XcodeCloudArtifact {
    .init(
        id: "artifact-1",
        fileType: "ARCHIVE_EXPORT",
        fileName: fileName,
        fileSize: 123,
        downloadURL: URL(string: "https://example.invalid/private")
    )
}

private actor XcodeCloudPaginationRecorder {
    private let nextLink: String
    private let firstPageIDs: [String]
    private(set) var requests: [XcodeCloudRequest] = []

    init(nextLink: String, firstPageIDs: [String] = ["product-page-1"]) {
        self.nextLink = nextLink
        self.firstPageIDs = firstPageIDs
    }

    func respond(to request: XcodeCloudRequest) throws -> Data {
        requests.append(request)
        if requests.count == 1 {
            return try paginationProductCollection(ids: firstPageIDs, nextLink: nextLink)
        }
        return try paginationProductCollection(ids: ["product-page-2"], nextLink: nil)
    }
}

private func paginationProductCollection(ids: [String], nextLink: String?) throws -> Data {
    var root: [String: Any] = [
        "data": ids.map { id in
            [
                "type": "ciProducts",
                "id": id,
                "attributes": ["name": id, "productType": "APP"],
            ]
        },
    ]
    if let nextLink {
        root["links"] = ["next": nextLink]
    }
    return try JSONSerialization.data(withJSONObject: root)
}

private actor XcodeCloudRequestRecorder {
    private(set) var requests: [XcodeCloudRequest] = []

    // Test-fixture routing intentionally mirrors every supported endpoint.
    // swiftlint:disable:next cyclomatic_complexity
    func respond(to request: XcodeCloudRequest) throws -> Data {
        requests.append(request)
        return switch (request.method, request.path) {
        case (.get, "/v1/ciProducts"):
            productCollection
        case (.get, let path) where path.hasSuffix("/workflows"):
            workflowCollection
        case (.get, let path) where path.hasSuffix("/buildRuns"):
            buildRunCollection
        case (.get, let path) where path.hasSuffix("/primaryRepositories"):
            primaryRepositoryCollection
        case (.get, let path) where path.hasSuffix("/additionalRepositories"):
            additionalRepositoryCollection
        case (.get, let path) where path.hasSuffix("/gitReferences"):
            gitReferenceCollection
        case (.get, let path) where path.hasPrefix("/v1/ciBuildRuns/") && path.hasSuffix("/actions"):
            buildActionCollection
        case (.get, "/v1/ciBuildActions/action-archive/artifacts"):
            archiveArtifactCollection
        case (.get, "/v1/ciBuildActions/action-test/artifacts"):
            logArtifactCollection
        case (.get, let path) where path.hasPrefix("/v1/ciBuildRuns/"):
            buildRunResponse
        case (.post, "/v1/ciBuildRuns"):
            buildRunResponse
        case (.get, let path) where path.hasPrefix("/v1/ciArtifacts/"):
            artifactResponse
        default:
            throw XcodeCloudTestError.unhandledRequest(request.path)
        }
    }
}

private actor LostStartRequestRecorder {
    private let revealAcceptedBuild: Bool
    private(set) var postCount = 0

    init(revealAcceptedBuild: Bool) {
        self.revealAcceptedBuild = revealAcceptedBuild
    }

    func respond(to request: XcodeCloudRequest) throws -> Data {
        switch (request.method, request.path) {
        case (.get, let path) where path.hasSuffix("/buildRuns"):
            return postCount > 0 && revealAcceptedBuild ? recoveredBuildRunCollection : buildRunCollection
        case (.post, "/v1/ciBuildRuns"):
            postCount += 1
            throw XcodeCloudError.api(status: 0, details: ["Network request failed"])
        default:
            throw XcodeCloudTestError.unhandledRequest(request.path)
        }
    }
}

private actor AmbiguousStartRequestRecorder {
    enum PostOutcome {
        case malformedSuccessfulResponse
        case cancellation
    }

    private let postOutcome: PostOutcome
    private(set) var postCount = 0

    init(postOutcome: PostOutcome) {
        self.postOutcome = postOutcome
    }

    func respond(to request: XcodeCloudRequest) throws -> Data {
        switch (request.method, request.path) {
        case (.get, let path) where path.hasSuffix("/buildRuns"):
            return buildRunCollection
        case (.post, "/v1/ciBuildRuns"):
            postCount += 1
            switch postOutcome {
            case .malformedSuccessfulResponse:
                return Data(#"{"data":{"type":"ciBuildRuns"}}"#.utf8)
            case .cancellation:
                throw CancellationError()
            }
        default:
            throw XcodeCloudTestError.unhandledRequest(request.path)
        }
    }
}

private enum XcodeCloudTestError: Error {
    case unhandledRequest(String)
}

private let productCollection = Data(#"""
{
  "data": [{
    "type": "ciProducts",
    "id": "product-1",
    "attributes": {
      "name": "FORMA",
      "createdDate": "2026-07-31T10:00:00Z",
      "productType": "APP"
    }
  }]
}
"""#.utf8)

private let workflowCollection = Data(#"""
{
  "data": [{
    "type": "ciWorkflows",
    "id": "workflow-1",
    "attributes": {
      "name": "Release",
      "description": "Archive and distribute",
      "isEnabled": true,
      "isLockedForEditing": false,
      "clean": true,
      "lastModifiedDate": "2026-07-31T11:00:00Z"
    }
  }]
}
"""#.utf8)

private let buildRunCollection = Data(#"""
{
  "data": [{
    "type": "ciBuildRuns",
    "id": "run-1",
    "attributes": {
      "number": 7,
      "createdDate": "2026-07-31T12:00:00Z",
      "startedDate": "2026-07-31T12:01:00Z",
      "finishedDate": "2026-07-31T12:10:00Z",
      "sourceCommit": {
        "commitSha": "abc123",
        "message": "Release FORMA",
        "webUrl": "https://example.invalid/commit/abc123"
      },
      "executionProgress": "COMPLETE",
      "completionStatus": "SUCCEEDED",
      "startReason": "MANUAL"
    },
    "relationships": {
      "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": "git-ref-1"}}
    }
  }]
}
"""#.utf8)

private let recoveredBuildRunCollection = Data(#"""
{
  "data": [
    {
      "type": "ciBuildRuns",
      "id": "run-recovered",
      "attributes": {
        "number": 8,
        "createdDate": "2026-07-31T12:11:00Z",
        "executionProgress": "PENDING",
        "startReason": "MANUAL"
      },
      "relationships": {
        "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": "git-ref-1"}}
      }
    },
    {
      "type": "ciBuildRuns",
      "id": "run-1",
      "attributes": {
        "number": 7,
        "createdDate": "2026-07-31T12:00:00Z",
        "executionProgress": "COMPLETE",
        "completionStatus": "SUCCEEDED",
        "startReason": "MANUAL"
      },
      "relationships": {
        "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": "git-ref-1"}}
      }
    }
  ]
}
"""#.utf8)

private let buildRunResponse = Data(#"""
{
  "data": {
    "type": "ciBuildRuns",
    "id": "run-1",
    "attributes": {
      "number": 7,
      "createdDate": "2026-07-31T12:00:00Z",
      "sourceCommit": {
        "commitSha": "abc123",
        "message": "Release FORMA"
      },
      "executionProgress": "RUNNING",
      "startReason": "MANUAL"
    },
    "relationships": {
      "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": "git-ref-1"}}
    }
  }
}
"""#.utf8)

private let primaryRepositoryCollection = Data(#"""
{
  "data": [{
    "type": "scmRepositories",
    "id": "repository-1",
    "attributes": {
      "ownerName": "mikhailbovt",
      "repositoryName": "forma_ios",
      "httpCloneUrl": "https://github.com/mikhailbovt/forma_ios.git",
      "lastAccessedDate": "2026-07-31T12:00:00Z"
    }
  }]
}
"""#.utf8)

private let additionalRepositoryCollection = Data(#"""
{
  "data": [{
    "type": "scmRepositories",
    "id": "repository-2",
    "attributes": {
      "ownerName": "mikhailbovt",
      "repositoryName": "shared-tools"
    }
  }]
}
"""#.utf8)

private let gitReferenceCollection = Data(#"""
{
  "data": [{
    "type": "scmGitReferences",
    "id": "reference-main",
    "attributes": {
      "name": "main",
      "canonicalName": "refs/heads/main",
      "isDeleted": false,
      "kind": "BRANCH"
    }
  }]
}
"""#.utf8)

private let buildActionCollection = Data(#"""
{
  "data": [
    {
      "type": "ciBuildActions",
      "id": "action-archive",
      "attributes": {"name": "Archive", "actionType": "ARCHIVE", "executionProgress": "COMPLETE"}
    },
    {
      "type": "ciBuildActions",
      "id": "action-test",
      "attributes": {"name": "Test", "actionType": "TEST", "executionProgress": "COMPLETE"}
    }
  ]
}
"""#.utf8)

private let archiveArtifactCollection = Data(#"""
{
  "data": [{
    "type": "ciArtifacts",
    "id": "artifact-archive",
    "attributes": {
      "fileType": "ARCHIVE_EXPORT",
      "fileName": "FORMA.ipa",
      "fileSize": 123,
      "downloadUrl": "https://example.invalid/archive"
    }
  }]
}
"""#.utf8)

private let logArtifactCollection = Data(#"""
{
  "data": [{
    "type": "ciArtifacts",
    "id": "artifact-log",
    "attributes": {
      "fileType": "LOG_BUNDLE",
      "fileName": "build.logbundle.zip",
      "fileSize": 456,
      "downloadUrl": "https://example.invalid/log"
    }
  }]
}
"""#.utf8)

private let artifactResponse = Data(#"""
{
  "data": {
    "type": "ciArtifacts",
    "id": "artifact-1",
    "attributes": {
      "fileType": "ARCHIVE_EXPORT",
      "fileName": "FORMA.ipa",
      "fileSize": 123,
      "downloadUrl": "https://example.invalid/artifact"
    }
  }
}
"""#.utf8)
