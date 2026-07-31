import Foundation

enum XcodeCloudWire {
    static func startBuildJSON(
        workflowID: String,
        gitReferenceID: String,
        clean: Bool?
    ) throws -> Data {
        try JSONEncoder().encode(BuildRunCreateRequest(data: .init(
            type: "ciBuildRuns",
            attributes: clean.map { .init(clean: $0) },
            relationships: .init(
                workflow: .init(data: .init(type: "ciWorkflows", id: workflowID)),
                sourceBranchOrTag: .init(data: .init(type: "scmGitReferences", id: gitReferenceID))
            )
        )))
    }

    static func decodeProducts(_ data: Data) throws -> [XcodeCloudProduct] {
        try decode(ProductCollection.self, data).data.map { resource in
            .init(
                id: resource.id,
                name: resource.attributes?.name,
                createdDate: resource.attributes?.createdDate,
                productType: resource.attributes?.productType
            )
        }
    }

    static func decodeNextPageLink(_ data: Data) throws -> String? {
        try decode(PaginationEnvelope.self, data).links?.next
    }

    static func decodeWorkflows(_ data: Data) throws -> [XcodeCloudWorkflow] {
        try decode(WorkflowCollection.self, data).data.map { resource in
            .init(
                id: resource.id,
                name: resource.attributes?.name,
                description: resource.attributes?.description,
                isEnabled: resource.attributes?.isEnabled,
                isLockedForEditing: resource.attributes?.isLockedForEditing,
                clean: resource.attributes?.clean,
                lastModifiedDate: resource.attributes?.lastModifiedDate
            )
        }
    }

    static func decodeRepositories(_ data: Data, isPrimary: Bool) throws -> [XcodeCloudRepository] {
        try decode(RepositoryCollection.self, data).data.map { resource in
            .init(
                id: resource.id,
                ownerName: resource.attributes?.ownerName,
                repositoryName: resource.attributes?.repositoryName,
                httpCloneURL: resource.attributes?.httpCloneUrl,
                lastAccessedDate: resource.attributes?.lastAccessedDate,
                isPrimary: isPrimary
            )
        }
    }

    static func decodeGitReferences(_ data: Data) throws -> [XcodeCloudGitReference] {
        try decode(GitReferenceCollection.self, data).data.map { resource in
            .init(
                id: resource.id,
                name: resource.attributes?.name,
                canonicalName: resource.attributes?.canonicalName,
                kind: resource.attributes?.kind,
                isDeleted: resource.attributes?.isDeleted
            )
        }
    }

    static func decodeBuildRuns(_ data: Data) throws -> [XcodeCloudBuildRun] {
        try decode(BuildRunCollection.self, data).data.map(mapBuildRun)
    }

    static func decodeBuildRun(_ data: Data) throws -> XcodeCloudBuildRun {
        mapBuildRun(try decode(BuildRunResponse.self, data).data)
    }

    static func decodeBuildActions(_ data: Data) throws -> [XcodeCloudBuildAction] {
        try decode(BuildActionCollection.self, data).data.map { resource in
            .init(
                id: resource.id,
                name: resource.attributes?.name,
                actionType: resource.attributes?.actionType,
                executionProgress: resource.attributes?.executionProgress,
                completionStatus: resource.attributes?.completionStatus
            )
        }
    }

    static func decodeArtifacts(_ data: Data) throws -> [XcodeCloudArtifact] {
        try decode(ArtifactCollection.self, data).data.map(mapArtifact)
    }

    static func decodeArtifact(_ data: Data) throws -> XcodeCloudArtifact {
        mapArtifact(try decode(ArtifactResponse.self, data).data)
    }

    private static func mapBuildRun(_ resource: BuildRunResource) -> XcodeCloudBuildRun {
        let commit = resource.attributes?.sourceCommit.map {
            XcodeCloudCommit(sha: $0.commitSha, message: $0.message, webURL: $0.webUrl)
        }
        return .init(
            id: resource.id,
            number: resource.attributes?.number,
            createdDate: resource.attributes?.createdDate,
            startedDate: resource.attributes?.startedDate,
            finishedDate: resource.attributes?.finishedDate,
            sourceCommit: commit,
            executionProgress: resource.attributes?.executionProgress,
            completionStatus: resource.attributes?.completionStatus,
            startReason: resource.attributes?.startReason,
            cancelReason: resource.attributes?.cancelReason,
            sourceGitReferenceID: resource.relationships?.sourceBranchOrTag?.data.id
        )
    }

    private static func mapArtifact(_ resource: ArtifactResource) -> XcodeCloudArtifact {
        .init(
            id: resource.id,
            fileType: resource.attributes?.fileType,
            fileName: resource.attributes?.fileName,
            fileSize: resource.attributes?.fileSize,
            downloadURL: resource.attributes?.downloadUrl
        )
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, _ data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw XcodeCloudError.api(
                status: 200,
                details: ["Apple returned an unexpected Xcode Cloud response shape"]
            )
        }
    }

    private struct ProductCollection: Decodable {
        var data: [ProductResource]
    }

    private struct PaginationEnvelope: Decodable {
        struct Links: Decodable {
            var next: String?
        }

        var links: Links?
    }

    private struct ProductResource: Decodable {
        struct Attributes: Decodable {
            var name: String?
            var createdDate: String?
            var productType: String?
        }

        var id: String
        var attributes: Attributes?
    }

    private struct WorkflowCollection: Decodable {
        var data: [WorkflowResource]
    }

    private struct WorkflowResource: Decodable {
        struct Attributes: Decodable {
            var name: String?
            var description: String?
            var isEnabled: Bool?
            var isLockedForEditing: Bool?
            var clean: Bool?
            var lastModifiedDate: String?
        }

        var id: String
        var attributes: Attributes?
    }

    private struct RepositoryCollection: Decodable {
        var data: [RepositoryResource]
    }

    private struct RepositoryResource: Decodable {
        struct Attributes: Decodable {
            var lastAccessedDate: String?
            var httpCloneUrl: URL?
            var ownerName: String?
            var repositoryName: String?
        }

        var id: String
        var attributes: Attributes?
    }

    private struct GitReferenceCollection: Decodable {
        var data: [GitReferenceResource]
    }

    private struct GitReferenceResource: Decodable {
        struct Attributes: Decodable {
            var name: String?
            var canonicalName: String?
            var isDeleted: Bool?
            var kind: String?
        }

        var id: String
        var attributes: Attributes?
    }

    private struct BuildRunCollection: Decodable {
        var data: [BuildRunResource]
    }

    private struct BuildRunResponse: Decodable {
        var data: BuildRunResource
    }

    private struct BuildRunResource: Decodable {
        struct Attributes: Decodable {
            struct Commit: Decodable {
                var commitSha: String?
                var message: String?
                var webUrl: URL?
            }

            var number: Int?
            var createdDate: String?
            var startedDate: String?
            var finishedDate: String?
            var sourceCommit: Commit?
            var executionProgress: String?
            var completionStatus: String?
            var startReason: String?
            var cancelReason: String?
        }

        struct Relationships: Decodable {
            var sourceBranchOrTag: DecodableToOneRelationship?
        }

        var id: String
        var attributes: Attributes?
        var relationships: Relationships?
    }

    private struct BuildActionCollection: Decodable {
        var data: [BuildActionResource]
    }

    private struct BuildActionResource: Decodable {
        struct Attributes: Decodable {
            var name: String?
            var actionType: String?
            var executionProgress: String?
            var completionStatus: String?
        }

        var id: String
        var attributes: Attributes?
    }

    private struct ArtifactCollection: Decodable {
        var data: [ArtifactResource]
    }

    private struct ArtifactResponse: Decodable {
        var data: ArtifactResource
    }

    private struct ArtifactResource: Decodable {
        struct Attributes: Decodable {
            var fileType: String?
            var fileName: String?
            var fileSize: Int64?
            var downloadUrl: URL?
        }

        var id: String
        var attributes: Attributes?
    }

    private struct DecodableResourceIdentifier: Decodable {
        var type: String
        var id: String
    }

    private struct DecodableToOneRelationship: Decodable {
        var data: DecodableResourceIdentifier
    }

    private struct ResourceIdentifier: Encodable {
        var type: String
        var id: String
    }

    private struct ToOneRelationship: Encodable {
        var data: ResourceIdentifier
    }

    private struct BuildRunCreateRequest: Encodable {
        struct DataValue: Encodable {
            struct Attributes: Encodable {
                var clean: Bool
            }

            struct Relationships: Encodable {
                var workflow: ToOneRelationship
                var sourceBranchOrTag: ToOneRelationship
            }

            var type: String
            var attributes: Attributes?
            var relationships: Relationships
        }

        var data: DataValue
    }
}
