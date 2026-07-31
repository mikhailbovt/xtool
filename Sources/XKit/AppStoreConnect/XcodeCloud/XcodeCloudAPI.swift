import Foundation

public struct XcodeCloudProduct: Sendable, Equatable {
    public var id: String
    public var name: String?
    public var createdDate: String?
    public var productType: String?

    public init(id: String, name: String?, createdDate: String?, productType: String?) {
        self.id = id
        self.name = name
        self.createdDate = createdDate
        self.productType = productType
    }
}

public struct XcodeCloudWorkflow: Sendable, Equatable {
    public var id: String
    public var name: String?
    public var description: String?
    public var isEnabled: Bool?
    public var isLockedForEditing: Bool?
    public var clean: Bool?
    public var lastModifiedDate: String?

    public init(
        id: String,
        name: String?,
        description: String?,
        isEnabled: Bool?,
        isLockedForEditing: Bool?,
        clean: Bool?,
        lastModifiedDate: String?
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.isEnabled = isEnabled
        self.isLockedForEditing = isLockedForEditing
        self.clean = clean
        self.lastModifiedDate = lastModifiedDate
    }
}

public struct XcodeCloudRepository: Sendable, Equatable {
    public var id: String
    public var ownerName: String?
    public var repositoryName: String?
    public var httpCloneURL: URL?
    public var lastAccessedDate: String?
    public var isPrimary: Bool

    public init(
        id: String,
        ownerName: String?,
        repositoryName: String?,
        httpCloneURL: URL?,
        lastAccessedDate: String?,
        isPrimary: Bool
    ) {
        self.id = id
        self.ownerName = ownerName
        self.repositoryName = repositoryName
        self.httpCloneURL = httpCloneURL
        self.lastAccessedDate = lastAccessedDate
        self.isPrimary = isPrimary
    }
}

public struct XcodeCloudGitReference: Sendable, Equatable {
    public var id: String
    public var name: String?
    public var canonicalName: String?
    public var kind: String?
    public var isDeleted: Bool?

    public init(
        id: String,
        name: String?,
        canonicalName: String?,
        kind: String?,
        isDeleted: Bool?
    ) {
        self.id = id
        self.name = name
        self.canonicalName = canonicalName
        self.kind = kind
        self.isDeleted = isDeleted
    }
}

public struct XcodeCloudCommit: Sendable, Equatable {
    public var sha: String?
    public var message: String?
    public var webURL: URL?

    public init(sha: String?, message: String?, webURL: URL?) {
        self.sha = sha
        self.message = message
        self.webURL = webURL
    }
}

public struct XcodeCloudBuildRun: Sendable, Equatable {
    public var id: String
    public var number: Int?
    public var createdDate: String?
    public var startedDate: String?
    public var finishedDate: String?
    public var sourceCommit: XcodeCloudCommit?
    public var executionProgress: String?
    public var completionStatus: String?
    public var startReason: String?
    public var cancelReason: String?
    public var sourceGitReferenceID: String?

    public init(
        id: String,
        number: Int?,
        createdDate: String?,
        startedDate: String?,
        finishedDate: String?,
        sourceCommit: XcodeCloudCommit?,
        executionProgress: String?,
        completionStatus: String?,
        startReason: String?,
        cancelReason: String?,
        sourceGitReferenceID: String? = nil
    ) {
        self.id = id
        self.number = number
        self.createdDate = createdDate
        self.startedDate = startedDate
        self.finishedDate = finishedDate
        self.sourceCommit = sourceCommit
        self.executionProgress = executionProgress
        self.completionStatus = completionStatus
        self.startReason = startReason
        self.cancelReason = cancelReason
        self.sourceGitReferenceID = sourceGitReferenceID
    }
}

public struct XcodeCloudBuildAction: Sendable, Equatable {
    public var id: String
    public var name: String?
    public var actionType: String?
    public var executionProgress: String?
    public var completionStatus: String?

    public init(
        id: String,
        name: String?,
        actionType: String?,
        executionProgress: String?,
        completionStatus: String?
    ) {
        self.id = id
        self.name = name
        self.actionType = actionType
        self.executionProgress = executionProgress
        self.completionStatus = completionStatus
    }
}

public struct XcodeCloudArtifact: Sendable, Equatable {
    public var id: String
    public var fileType: String?
    public var fileName: String?
    public var fileSize: Int64?
    public var downloadURL: URL?
    public var actionID: String?
    public var actionName: String?

    public init(
        id: String,
        fileType: String?,
        fileName: String?,
        fileSize: Int64?,
        downloadURL: URL?,
        actionID: String? = nil,
        actionName: String? = nil
    ) {
        self.id = id
        self.fileType = fileType
        self.fileName = fileName
        self.fileSize = fileSize
        self.downloadURL = downloadURL
        self.actionID = actionID
        self.actionName = actionName
    }
}

public struct XcodeCloudAPI: Sendable {
    public var listProducts: @Sendable (_ limit: Int) async throws -> [XcodeCloudProduct]
    public var listWorkflows: @Sendable (
        _ productID: String,
        _ limit: Int
    ) async throws -> [XcodeCloudWorkflow]
    public var listRepositories: @Sendable (
        _ productID: String,
        _ limit: Int
    ) async throws -> [XcodeCloudRepository]
    public var listGitReferences: @Sendable (
        _ repositoryID: String,
        _ limit: Int
    ) async throws -> [XcodeCloudGitReference]
    public var listBuilds: @Sendable (
        _ workflowID: String,
        _ limit: Int
    ) async throws -> [XcodeCloudBuildRun]
    public var getBuild: @Sendable (_ buildRunID: String) async throws -> XcodeCloudBuildRun
    public var startBuild: @Sendable (
        _ workflowID: String,
        _ gitReferenceID: String,
        _ clean: Bool?
    ) async throws -> XcodeCloudBuildRun
    public var listArtifacts: @Sendable (_ buildRunID: String) async throws -> [XcodeCloudArtifact]
    public var getArtifact: @Sendable (_ artifactID: String) async throws -> XcodeCloudArtifact

    public init(
        listProducts: @Sendable @escaping (Int) async throws -> [XcodeCloudProduct],
        listWorkflows: @Sendable @escaping (String, Int) async throws -> [XcodeCloudWorkflow],
        listRepositories: @Sendable @escaping (String, Int) async throws -> [XcodeCloudRepository],
        listGitReferences: @Sendable @escaping (String, Int) async throws -> [XcodeCloudGitReference],
        listBuilds: @Sendable @escaping (String, Int) async throws -> [XcodeCloudBuildRun],
        getBuild: @Sendable @escaping (String) async throws -> XcodeCloudBuildRun,
        startBuild: @Sendable @escaping (String, String, Bool?) async throws -> XcodeCloudBuildRun,
        listArtifacts: @Sendable @escaping (String) async throws -> [XcodeCloudArtifact],
        getArtifact: @Sendable @escaping (String) async throws -> XcodeCloudArtifact
    ) {
        self.listProducts = listProducts
        self.listWorkflows = listWorkflows
        self.listRepositories = listRepositories
        self.listGitReferences = listGitReferences
        self.listBuilds = listBuilds
        self.getBuild = getBuild
        self.startBuild = startBuild
        self.listArtifacts = listArtifacts
        self.getArtifact = getArtifact
    }
}

public enum XcodeCloudError: Error, LocalizedError, Equatable {
    case invalidIdentifier(String)
    case invalidLimit(Int)
    case api(status: Int, details: [String])
    case invalidPagination(String)
    case invalidArtifact(String)
    case artifactDownloadFailed(status: Int?)
    case startOutcomeUnknown(workflowID: String, gitReferenceID: String, candidateBuildRunIDs: [String])

    public var errorDescription: String? {
        switch self {
        case .invalidIdentifier(let kind):
            return "The Xcode Cloud \(kind) ID must not be empty."
        case .invalidLimit(let limit):
            return "The Xcode Cloud result limit must be between 1 and 200 (received \(limit))."
        case .api(let status, let details):
            if details.isEmpty {
                return "App Store Connect API request failed with HTTP \(status)."
            } else {
                return "App Store Connect API request failed with HTTP \(status): "
                    + details.joined(separator: "; ")
            }
        case .invalidPagination(let reason):
            return "The Xcode Cloud pagination response is invalid: \(reason)."
        case .invalidArtifact(let reason):
            return "The Xcode Cloud artifact is invalid: \(reason)."
        case .artifactDownloadFailed(let status):
            if let status {
                return "The Xcode Cloud artifact download failed with HTTP \(status)."
            } else {
                return "The Xcode Cloud artifact download failed."
            }
        case .startOutcomeUnknown(let workflowID, let gitReferenceID, let candidates):
            let suffix = candidates.isEmpty
                ? "No new run is visible yet."
                : "Candidate run IDs: \(candidates.map(Self.sanitize).joined(separator: ", "))."
            return "Apple may have accepted the Xcode Cloud build, but the response was lost. "
                + "Do not run start again blindly. Inspect `xtool xcode-cloud builds "
                + "\(Self.sanitize(workflowID))` and match Git reference "
                + "\(Self.sanitize(gitReferenceID)). \(suffix)"
        }
    }

    static func sanitize(_ value: String) -> String {
        let printable = value.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) || scalar == " "
        }
        return String(String.UnicodeScalarView(printable)).prefix(512).description
    }
}

enum XcodeCloudRequestMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
}

struct XcodeCloudRequest: Sendable, Equatable {
    var method: XcodeCloudRequestMethod
    var path: String
    var queryItems: [URLQueryItem]
    var body: Data?
}

struct XcodeCloudRequestExecutor: Sendable {
    var perform: @Sendable (_ request: XcodeCloudRequest) async throws -> Data
}

extension XcodeCloudAPI {
    static func client(executor: XcodeCloudRequestExecutor) -> Self {
        let client = AppStoreConnectXcodeCloudClient(executor: executor)
        return Self(
            listProducts: { try await client.listProducts(limit: $0) },
            listWorkflows: { try await client.listWorkflows(productID: $0, limit: $1) },
            listRepositories: { try await client.listRepositories(productID: $0, limit: $1) },
            listGitReferences: { try await client.listGitReferences(repositoryID: $0, limit: $1) },
            listBuilds: { try await client.listBuilds(workflowID: $0, limit: $1) },
            getBuild: { try await client.getBuild(id: $0) },
            startBuild: { try await client.startBuild(workflowID: $0, gitReferenceID: $1, clean: $2) },
            listArtifacts: { try await client.listArtifacts(buildRunID: $0) },
            getArtifact: { try await client.getArtifact(id: $0) }
        )
    }
}

private actor AppStoreConnectXcodeCloudClient {
    private let executor: XcodeCloudRequestExecutor

    init(executor: XcodeCloudRequestExecutor) {
        self.executor = executor
    }

    func listProducts(limit: Int) async throws -> [XcodeCloudProduct] {
        try Self.validate(limit: limit)
        return try await paginatedRequest(
            path: "/v1/ciProducts",
            queryItems: [
                .init(name: "fields[ciProducts]", value: "name,createdDate,productType"),
                .init(name: "limit", value: String(limit)),
            ],
            maximumResultCount: limit,
            decode: XcodeCloudWire.decodeProducts
        )
    }

    func listWorkflows(productID: String, limit: Int) async throws -> [XcodeCloudWorkflow] {
        let id = try Self.pathComponent(productID, kind: "product")
        try Self.validate(limit: limit)
        return try await paginatedRequest(
            path: "/v1/ciProducts/\(id)/workflows",
            queryItems: [
                .init(
                    name: "fields[ciWorkflows]",
                    value: "name,description,isEnabled,isLockedForEditing,clean,lastModifiedDate"
                ),
                .init(name: "limit", value: String(limit)),
            ],
            maximumResultCount: limit,
            decode: XcodeCloudWire.decodeWorkflows
        )
    }

    func listRepositories(productID: String, limit: Int) async throws -> [XcodeCloudRepository] {
        let id = try Self.pathComponent(productID, kind: "product")
        try Self.validate(limit: limit)
        let queryItems = [
            URLQueryItem(
                name: "fields[scmRepositories]",
                value: "lastAccessedDate,httpCloneUrl,ownerName,repositoryName"
            ),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        let primary = try await paginatedRequest(
            path: "/v1/ciProducts/\(id)/primaryRepositories",
            queryItems: queryItems,
            maximumResultCount: limit,
            decode: { try XcodeCloudWire.decodeRepositories($0, isPrimary: true) }
        )
        let remainingLimit = limit - primary.count
        guard remainingLimit > 0 else {
            return primary
        }
        let additionalQueryItems = queryItems.map { queryItem in
            queryItem.name == "limit"
                ? URLQueryItem(name: "limit", value: String(remainingLimit))
                : queryItem
        }
        let additional = try await paginatedRequest(
            path: "/v1/ciProducts/\(id)/additionalRepositories",
            queryItems: additionalQueryItems,
            maximumResultCount: remainingLimit,
            decode: { try XcodeCloudWire.decodeRepositories($0, isPrimary: false) }
        )
        try Self.ensureItemCapacity(currentCount: primary.count, adding: additional.count)
        return primary + additional
    }

    func listGitReferences(repositoryID: String, limit: Int) async throws -> [XcodeCloudGitReference] {
        let id = try Self.pathComponent(repositoryID, kind: "repository")
        try Self.validate(limit: limit)
        return try await paginatedRequest(
            path: "/v1/scmRepositories/\(id)/gitReferences",
            queryItems: [
                .init(name: "fields[scmGitReferences]", value: "name,canonicalName,isDeleted,kind"),
                .init(name: "limit", value: String(limit)),
            ],
            maximumResultCount: limit,
            decode: XcodeCloudWire.decodeGitReferences
        )
    }

    func listBuilds(workflowID: String, limit: Int) async throws -> [XcodeCloudBuildRun] {
        let id = try Self.pathComponent(workflowID, kind: "workflow")
        try Self.validate(limit: limit)
        return try await paginatedRequest(
            path: "/v1/ciWorkflows/\(id)/buildRuns",
            queryItems: [
                .init(name: "fields[ciBuildRuns]", value: Self.buildRunFields),
                .init(name: "include", value: "sourceBranchOrTag"),
                .init(name: "sort", value: "-number"),
                .init(name: "limit", value: String(limit)),
            ],
            maximumResultCount: limit,
            decode: XcodeCloudWire.decodeBuildRuns
        )
    }

    func getBuild(id: String) async throws -> XcodeCloudBuildRun {
        let id = try Self.pathComponent(id, kind: "build run")
        let data = try await request(
            method: .get,
            path: "/v1/ciBuildRuns/\(id)",
            queryItems: [
                .init(name: "fields[ciBuildRuns]", value: Self.buildRunFields),
                .init(name: "include", value: "sourceBranchOrTag"),
            ]
        )
        return try XcodeCloudWire.decodeBuildRun(data)
    }

    func startBuild(
        workflowID: String,
        gitReferenceID: String,
        clean: Bool?
    ) async throws -> XcodeCloudBuildRun {
        let workflowID = try Self.identifier(workflowID, kind: "workflow")
        let gitReferenceID = try Self.identifier(gitReferenceID, kind: "Git reference")
        let baselineIDs = Set(try await listBuilds(workflowID: workflowID, limit: 20).map(\.id))
        let body = try XcodeCloudWire.startBuildJSON(
            workflowID: workflowID,
            gitReferenceID: gitReferenceID,
            clean: clean
        )
        do {
            let data = try await request(
                method: .post,
                path: "/v1/ciBuildRuns",
                queryItems: [],
                body: body
            )
            return try XcodeCloudWire.decodeBuildRun(data)
        } catch {
            guard Self.isAmbiguousStartFailure(error) else { throw error }
            let builds = try? await listBuilds(workflowID: workflowID, limit: 20)
            let candidates = (builds ?? []).filter { build in
                !baselineIDs.contains(build.id)
                    && build.sourceGitReferenceID == gitReferenceID
                    && build.startReason == "MANUAL"
            }
            // Apple's create-build request has no correlation key. Even one new
            // matching run could belong to another actor, so candidates are for
            // manual inspection rather than proof that our POST created it.
            throw XcodeCloudError.startOutcomeUnknown(
                workflowID: workflowID,
                gitReferenceID: gitReferenceID,
                candidateBuildRunIDs: candidates.map(\.id)
            )
        }
    }

    func listArtifacts(buildRunID: String) async throws -> [XcodeCloudArtifact] {
        let buildRunID = try Self.pathComponent(buildRunID, kind: "build run")
        let actions = try await paginatedRequest(
            path: "/v1/ciBuildRuns/\(buildRunID)/actions",
            queryItems: [
                .init(
                    name: "fields[ciBuildActions]",
                    value: "name,actionType,executionProgress,completionStatus"
                ),
                .init(name: "limit", value: "200"),
            ],
            maximumResultCount: nil,
            decode: XcodeCloudWire.decodeBuildActions
        )
        var result: [XcodeCloudArtifact] = []
        for action in actions {
            let actionID = try Self.pathComponent(action.id, kind: "build action")
            let artifacts = try await paginatedRequest(
                path: "/v1/ciBuildActions/\(actionID)/artifacts",
                queryItems: [
                    .init(name: "fields[ciArtifacts]", value: "fileType,fileName,fileSize,downloadUrl"),
                    .init(name: "limit", value: "200"),
                ],
                maximumResultCount: nil,
                decode: XcodeCloudWire.decodeArtifacts
            )
            let actionArtifacts = artifacts.map { artifact in
                var artifact = artifact
                artifact.actionID = action.id
                artifact.actionName = action.name
                return artifact
            }
            try Self.ensureItemCapacity(currentCount: result.count, adding: actionArtifacts.count)
            result += actionArtifacts
        }
        return result
    }

    func getArtifact(id: String) async throws -> XcodeCloudArtifact {
        let id = try Self.pathComponent(id, kind: "artifact")
        let data = try await request(
            method: .get,
            path: "/v1/ciArtifacts/\(id)",
            queryItems: [
                .init(name: "fields[ciArtifacts]", value: "fileType,fileName,fileSize,downloadUrl"),
            ]
        )
        return try XcodeCloudWire.decodeArtifact(data)
    }

    private func paginatedRequest<Element>(
        path: String,
        queryItems: [URLQueryItem],
        maximumResultCount: Int?,
        decode: (Data) throws -> [Element]
    ) async throws -> [Element] {
        var currentRequest = XcodeCloudRequest(
            method: .get,
            path: path,
            queryItems: queryItems,
            body: nil
        )
        var visitedRequests: Set<String> = []
        var result: [Element] = []
        var pageCount = 0

        while true {
            guard pageCount < Self.maximumPageCount else {
                throw XcodeCloudError.invalidPagination("the response exceeded the page limit")
            }
            let requestKey = Self.paginationKey(currentRequest)
            guard visitedRequests.insert(requestKey).inserted else {
                throw XcodeCloudError.invalidPagination("Apple returned a cyclic next-page link")
            }

            let data = try await request(
                method: currentRequest.method,
                path: currentRequest.path,
                queryItems: currentRequest.queryItems
            )
            let page = try decode(data)
            try Self.ensureItemCapacity(currentCount: 0, adding: page.count)
            if let maximumResultCount {
                let remainingCount = maximumResultCount - result.count
                result.append(contentsOf: page.prefix(remainingCount))
                if page.count >= remainingCount {
                    return result
                }
            } else {
                try Self.ensureItemCapacity(currentCount: result.count, adding: page.count)
                result += page
            }
            pageCount += 1

            guard let nextLink = try XcodeCloudWire.decodeNextPageLink(data) else {
                return result
            }
            currentRequest = try Self.paginationRequest(for: nextLink)
        }
    }

    private func request(
        method: XcodeCloudRequestMethod,
        path: String,
        queryItems: [URLQueryItem],
        body: Data? = nil
    ) async throws -> Data {
        try await executor.perform(.init(
            method: method,
            path: path,
            queryItems: queryItems,
            body: body
        ))
    }

    private static let buildRunFields = [
        "number",
        "createdDate",
        "startedDate",
        "finishedDate",
        "sourceCommit",
        "executionProgress",
        "completionStatus",
        "startReason",
        "cancelReason",
        "sourceBranchOrTag",
    ].joined(separator: ",")

    private static let trustedPaginationHost = "api.appstoreconnect.apple.com"
    private static let maximumPageCount = 100
    private static let maximumItemCount = 20_000
    private static func paginationRequest(for link: String) throws -> XcodeCloudRequest {
        guard let components = URLComponents(string: link),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == trustedPaginationHost,
              components.user == nil,
              components.password == nil,
              components.port == nil || components.port == 443,
              components.fragment == nil,
              components.path.hasPrefix("/v1/")
        else {
            throw XcodeCloudError.invalidPagination("Apple returned an untrusted next-page URL")
        }
        return .init(
            method: .get,
            path: components.path,
            queryItems: components.queryItems ?? [],
            body: nil
        )
    }

    private static func paginationKey(_ request: XcodeCloudRequest) -> String {
        var components = URLComponents()
        components.scheme = "https"
        components.host = trustedPaginationHost
        components.path = request.path
        components.queryItems = request.queryItems.sorted { first, second in
            let firstKey = "\(first.name)\u{0}\(first.value ?? "")"
            let secondKey = "\(second.name)\u{0}\(second.value ?? "")"
            return firstKey < secondKey
        }
        return components.string ?? request.path
    }

    private static func ensureItemCapacity(currentCount: Int, adding count: Int) throws {
        guard count <= maximumItemCount - currentCount else {
            throw XcodeCloudError.invalidPagination("the response exceeded the item limit")
        }
    }

    private static func isAmbiguousStartFailure(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        guard let error = error as? XcodeCloudError else { return false }
        if case .api(let status, _) = error {
            // A status of 200 here represents a successful 2xx response whose
            // body could not be decoded. The non-idempotent POST has therefore
            // already been accepted even though its build-run ID is unknown.
            return status == 0 || status == 200 || status >= 500
        }
        return false
    }

    private static func validate(limit: Int) throws {
        guard (1...200).contains(limit) else { throw XcodeCloudError.invalidLimit(limit) }
    }

    private static func identifier(_ value: String, kind: String) throws -> String {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw XcodeCloudError.invalidIdentifier(kind) }
        return value
    }

    private static func pathComponent(_ value: String, kind: String) throws -> String {
        let value = try identifier(value, kind: kind)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard value.unicodeScalars.allSatisfy(allowed.contains) else {
            throw XcodeCloudError.invalidIdentifier(kind)
        }
        return value
    }
}
