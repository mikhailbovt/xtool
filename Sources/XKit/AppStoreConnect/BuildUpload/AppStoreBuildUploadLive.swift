import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Dependencies
import HTTPTypes

public extension AppStoreBuildUploadAPI {
    static func live(key: ASCKey) -> Self {
        @Dependency(\.httpClient) var httpClient
        let client = AppStoreConnectBuildUploadClient(key: key, httpClient: httpClient)
        return Self(
            findApp: { try await client.findApp(bundleIdentifier: $0) },
            createBuildUpload: { try await client.createBuildUpload(appID: $0, info: $1) },
            reserveFile: { try await client.reserveFile(buildUploadID: $0, fileName: $1, fileSize: $2) },
            commitFile: { try await client.commitFile(fileID: $0, checksums: $1) },
            getBuildUpload: { try await client.getBuildUpload(id: $0) },
            deleteBuildUpload: { try await client.deleteBuildUpload(id: $0) }
        )
    }
}

public extension AppStorePresignedTransport {
    static func live() -> Self {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(
            configuration: configuration,
            delegate: AppStoreNoRedirectDelegate(),
            delegateQueue: nil
        )
        return Self { operation, source in
            let values = try source.fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true,
                  let fileSize = values.fileSize,
                  Int64(fileSize) == source.length
            else {
                throw AppStoreUploadError.invalidArtifact("an upload source changed before transfer")
            }
            var request = URLRequest(url: operation.url)
            request.httpMethod = operation.method
            for header in operation.headers {
                request.addValue(header.value, forHTTPHeaderField: header.name)
            }

            // This dedicated ephemeral session has no ASC auth middleware, cookies,
            // credential store, cache, or redirects. A redirect could otherwise
            // replay the capability-bearing request body to another origin.
            let response: URLResponse
            do {
                (_, response) = try await session.upload(for: request, fromFile: source.fileURL)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Transport errors can include the complete request URL. Apple's
                // presigned URLs are bearer capabilities, so never surface the
                // underlying error text or URL to callers.
                throw AppStoreUploadError.partTransportFailed
            }
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AppStoreUploadError.partTransportFailed
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                throw AppStoreUploadError.partUploadFailed(status: httpResponse.statusCode)
            }
        }
    }
}

private final class AppStoreNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private actor AppStoreConnectBuildUploadClient {
    private static let baseURL = URL(string: "https://api.appstoreconnect.apple.com")!

    private let generator: ASCJWTGenerator
    private let httpClient: any HTTPClientProtocol

    init(key: ASCKey, httpClient: any HTTPClientProtocol) {
        self.generator = ASCJWTGenerator(key: key)
        self.httpClient = httpClient
    }

    func findApp(bundleIdentifier: String) async throws -> AppStoreAppRecord {
        let data = try await perform(
            method: .get,
            path: "/v1/apps",
            queryItems: [
                URLQueryItem(name: "filter[bundleId]", value: bundleIdentifier),
                URLQueryItem(name: "fields[apps]", value: "bundleId,name"),
                URLQueryItem(name: "limit", value: "2"),
            ],
            body: nil
        )
        let response: AppsResponse = try Self.decode(data)
        let exact = response.data.filter { $0.attributes?.bundleId == bundleIdentifier }
        guard !exact.isEmpty else { throw AppStoreUploadError.appNotFound(bundleIdentifier) }
        guard exact.count == 1, let app = exact.first else {
            throw AppStoreUploadError.duplicateApps(bundleIdentifier)
        }
        return AppStoreAppRecord(
            id: app.id,
            bundleIdentifier: bundleIdentifier,
            name: app.attributes?.name
        )
    }

    func createBuildUpload(
        appID: String,
        info: AppStoreIPAInfo
    ) async throws -> AppStoreBuildUploadRecord {
        let body = try AppStoreBuildUploadWire.createBuildUploadJSON(appID: appID, info: info)
        let data = try await perform(
            method: .post,
            path: "/v1/buildUploads",
            queryItems: [],
            body: body
        )
        return try AppStoreBuildUploadWire.decodeBuildUpload(data)
    }

    func reserveFile(
        buildUploadID: String,
        fileName: String,
        fileSize: Int64
    ) async throws -> AppStoreBuildUploadFile {
        let body = try AppStoreBuildUploadWire.reserveFileJSON(
            buildUploadID: buildUploadID,
            fileName: fileName,
            fileSize: fileSize
        )
        let data = try await perform(
            method: .post,
            path: "/v1/buildUploadFiles",
            queryItems: [],
            body: body
        )
        return try AppStoreBuildUploadWire.decodeBuildUploadFile(data)
    }

    func commitFile(fileID: String, checksums: AppStoreUploadChecksums) async throws {
        let body = try AppStoreBuildUploadWire.commitFileJSON(
            fileID: fileID,
            checksum: checksums
        )
        _ = try await perform(
            method: .patch,
            path: "/v1/buildUploadFiles/\(Self.pathComponent(fileID))",
            queryItems: [],
            body: body
        )
    }

    func getBuildUpload(id: String) async throws -> AppStoreBuildUploadRecord {
        let data = try await perform(
            method: .get,
            path: "/v1/buildUploads/\(Self.pathComponent(id))",
            queryItems: [],
            body: nil
        )
        return try AppStoreBuildUploadWire.decodeBuildUpload(data)
    }

    func deleteBuildUpload(id: String) async throws {
        _ = try await perform(
            method: .delete,
            path: "/v1/buildUploads/\(Self.pathComponent(id))",
            queryItems: [],
            body: nil
        )
    }

    private func perform(
        method: HTTPRequest.Method,
        path: String,
        queryItems: [URLQueryItem],
        body: Data?
    ) async throws -> Data {
        guard var components = URLComponents(url: Self.baseURL, resolvingAgainstBaseURL: false) else {
            throw AppStoreUploadError.api(status: 0, details: ["Could not construct the API request"])
        }
        components.path = path
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else {
            throw AppStoreUploadError.api(status: 0, details: ["Could not construct the API request"])
        }

        var request = HTTPRequest(method: method, url: url)
        request.headerFields[.authorization] = "Bearer \(try await generator.generate())"
        request.headerFields[.accept] = "application/json"
        if body != nil {
            request.headerFields[.contentType] = "application/json"
        }

        let response: HTTPResponse
        let responseBody: Data
        do {
            (response, responseBody) = try await httpClient.makeRequest(request, body: body)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Do not allow transport diagnostics to echo the JWT header.
            throw AppStoreUploadError.api(status: 0, details: ["Network request failed"])
        }
        guard (200..<300).contains(response.status.code) else {
            let error = try? JSONDecoder().decode(APIErrorResponse.self, from: responseBody)
            let details = error?.errors.map { item in
                AppStoreUploadError.sanitize([item.code, item.title, item.detail]
                    .compactMap { $0 }
                    .joined(separator: ": "))
            } ?? []
            throw AppStoreUploadError.api(status: response.status.code, details: details)
        }
        return responseBody
    }

    private static func decode<Response: Decodable>(_ data: Data) throws -> Response {
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw AppStoreUploadError.api(
                status: 200,
                details: ["Apple returned an unexpected response shape"]
            )
        }
    }

    private static func pathComponent(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private struct AppsResponse: Decodable {
        struct Resource: Decodable {
            struct Attributes: Decodable {
                var bundleId: String?
                var name: String?
            }

            var id: String
            var attributes: Attributes?
        }

        var data: [Resource]
    }

    private struct APIErrorResponse: Decodable {
        struct Item: Decodable {
            var code: String?
            var title: String?
            var detail: String?
        }

        var errors: [Item]
    }
}

enum AppStoreBuildUploadWire {
    static func createBuildUploadJSON(appID: String, info: AppStoreIPAInfo) throws -> Data {
        try encode(BuildUploadCreateRequest(data: .init(
            type: "buildUploads",
            attributes: .init(
                cfBundleShortVersionString: info.shortVersion,
                cfBundleVersion: info.buildVersion,
                platform: info.platform.rawValue
            ),
            relationships: .init(app: .init(data: .init(type: "apps", id: appID)))
        )))
    }

    static func reserveFileJSON(
        buildUploadID: String,
        fileName: String,
        fileSize: Int64
    ) throws -> Data {
        try encode(BuildUploadFileCreateRequest(data: .init(
            type: "buildUploadFiles",
            attributes: .init(
                assetType: "ASSET",
                fileName: fileName,
                fileSize: fileSize,
                uti: "com.apple.ipa"
            ),
            relationships: .init(buildUpload: .init(
                data: .init(type: "buildUploads", id: buildUploadID)
            ))
        )))
    }

    static func commitFileJSON(
        fileID: String,
        checksum: AppStoreUploadChecksums
    ) throws -> Data {
        try encode(BuildUploadFileUpdateRequest(data: .init(
            type: "buildUploadFiles",
            id: fileID,
            attributes: .init(
                sourceFileChecksums: .init(
                    file: .init(hash: checksum.sha256, algorithm: "SHA_256")
                ),
                uploaded: true
            )
        )))
    }

    static func decodeBuildUpload(_ data: Data) throws -> AppStoreBuildUploadRecord {
        let response: BuildUploadResponse = try decode(data)
        let stateEnvelope = response.data.attributes?.state
        let state: AppStoreBuildUploadRecord.State = switch stateEnvelope?.state {
        case "AWAITING_UPLOAD": .awaitingUpload
        case "PROCESSING": .processing
        case "FAILED": .failed
        case "COMPLETE": .complete
        case .some(let value): .unknown(value)
        case nil: .unknown("MISSING")
        }
        let mapDetail: (StateDetail) -> AppStoreUploadStateDetail = {
            .init(code: $0.code, description: $0.description)
        }
        return AppStoreBuildUploadRecord(
            id: response.data.id,
            state: state,
            errors: stateEnvelope?.errors?.map(mapDetail) ?? [],
            warnings: stateEnvelope?.warnings?.map(mapDetail) ?? [],
            infos: stateEnvelope?.infos?.map(mapDetail) ?? []
        )
    }

    static func decodeBuildUploadFile(_ data: Data) throws -> AppStoreBuildUploadFile {
        let response: BuildUploadFileResponse = try decode(data)
        let operations = try (response.data.attributes?.uploadOperations ?? []).map { operation in
            guard let method = operation.method,
                  let urlValue = operation.url,
                  let url = URL(string: urlValue),
                  let offset = operation.offset,
                  let length = operation.length
            else {
                throw AppStoreUploadError.invalidOperations("an operation is missing required fields")
            }
            let headers = try (operation.requestHeaders ?? []).map { header in
                guard let name = header.name, let value = header.value else {
                    throw AppStoreUploadError.invalidOperations("an operation header is incomplete")
                }
                return AppStoreUploadHeader(name: name, value: value)
            }
            return AppStoreUploadOperation(
                method: method,
                url: url,
                offset: offset,
                length: length,
                headers: headers,
                partNumber: operation.partNumber
            )
        }
        return AppStoreBuildUploadFile(id: response.data.id, operations: operations)
    }

    private static func encode<Value: Encodable>(_ value: Value) throws -> Data {
        try JSONEncoder().encode(value)
    }

    private static func decode<Value: Decodable>(_ data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            throw AppStoreUploadError.api(
                status: 200,
                details: ["Apple returned an unexpected response shape"]
            )
        }
    }

    private struct ResourceIdentifier: Encodable {
        var type: String
        var id: String
    }

    private struct ToOneRelationship: Encodable {
        var data: ResourceIdentifier
    }

    private struct BuildUploadCreateRequest: Encodable {
        struct DataValue: Encodable {
            struct Attributes: Encodable {
                var cfBundleShortVersionString: String
                var cfBundleVersion: String
                var platform: String
            }

            struct Relationships: Encodable {
                var app: ToOneRelationship
            }

            var type: String
            var attributes: Attributes
            var relationships: Relationships
        }

        var data: DataValue
    }

    private struct BuildUploadFileCreateRequest: Encodable {
        struct DataValue: Encodable {
            struct Attributes: Encodable {
                var assetType: String
                var fileName: String
                var fileSize: Int64
                var uti: String
            }

            struct Relationships: Encodable {
                var buildUpload: ToOneRelationship
            }

            var type: String
            var attributes: Attributes
            var relationships: Relationships
        }

        var data: DataValue
    }

    private struct BuildUploadFileUpdateRequest: Encodable {
        struct DataValue: Encodable {
            struct Attributes: Encodable {
                struct Checksums: Encodable {
                    struct Checksum: Encodable {
                        var hash: String
                        var algorithm: String
                    }

                    var file: Checksum
                }

                var sourceFileChecksums: Checksums
                var uploaded: Bool
            }

            var type: String
            var id: String
            var attributes: Attributes
        }

        var data: DataValue
    }

    private struct StateDetail: Decodable {
        var code: String?
        var description: String?
    }

    private struct BuildUploadResponse: Decodable {
        struct Resource: Decodable {
            struct Attributes: Decodable {
                struct State: Decodable {
                    var state: String?
                    var errors: [StateDetail]?
                    var warnings: [StateDetail]?
                    var infos: [StateDetail]?
                }

                var state: State?
            }

            var id: String
            var attributes: Attributes?
        }

        var data: Resource
    }

    private struct BuildUploadFileResponse: Decodable {
        struct Resource: Decodable {
            struct Attributes: Decodable {
                struct UploadOperation: Decodable {
                    struct Header: Decodable {
                        var name: String?
                        var value: String?
                    }

                    var method: String?
                    var url: String?
                    var offset: Int64?
                    var length: Int64?
                    var requestHeaders: [Header]?
                    var partNumber: Int64?
                }

                var uploadOperations: [UploadOperation]?
            }

            var id: String
            var attributes: Attributes?
        }

        var data: Resource
    }
}
