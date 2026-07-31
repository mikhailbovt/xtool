import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Dependencies
import HTTPTypes

public extension XcodeCloudAPI {
    static func live(key: ASCKey) -> Self {
        @Dependency(\.httpClient) var httpClient
        let transport = AppStoreConnectXcodeCloudTransport(key: key, httpClient: httpClient)
        return .client(executor: .init { try await transport.perform($0) })
    }
}

public struct XcodeCloudArtifactDownloader: Sendable {
    public var download: @Sendable (
        _ artifact: XcodeCloudArtifact,
        _ destination: URL
    ) async throws -> URL

    public init(
        download: @Sendable @escaping (
            XcodeCloudArtifact,
            URL
        ) async throws -> URL
    ) {
        self.download = download
    }
}

public extension XcodeCloudArtifactDownloader {
    static func live(maximumFileSize: Int64 = 8 * 1_024 * 1_024 * 1_024) -> Self {
        configured(
            maximumFileSize: maximumFileSize,
            transport: .live()
        )
    }
}

extension XcodeCloudArtifactDownloader {
    static func configured(
        maximumFileSize: Int64,
        transport: XcodeCloudArtifactDownloadTransport
    ) -> Self {
        Self { artifact, destination in
            let plan = try makeXcodeCloudArtifactDownloadPlan(
                artifact: artifact,
                destination: destination,
                maximumFileSize: maximumFileSize
            )
            return try await executeXcodeCloudArtifactDownload(plan, transport: transport)
        }
    }
}

private struct XcodeCloudArtifactDownloadPlan: Sendable {
    var source: URL
    var destination: URL
    var staging: URL
    var expectedSize: Int64
    var maximumFileSize: Int64
}

private func makeXcodeCloudArtifactDownloadPlan(
    artifact: XcodeCloudArtifact,
    destination: URL,
    maximumFileSize: Int64
) throws -> XcodeCloudArtifactDownloadPlan {
    let expectedSize = try validatedXcodeCloudArtifactSize(
        artifact.fileSize,
        maximumFileSize: maximumFileSize
    )
    let source = try validatedXcodeCloudArtifactURL(artifact.downloadURL)
    let destination = try validatedXcodeCloudArtifactDestination(destination)
    let staging = destination.deletingLastPathComponent()
        .appendingPathComponent(".xtool-xcode-cloud-\(UUID().uuidString).download")
    return XcodeCloudArtifactDownloadPlan(
        source: source,
        destination: destination,
        staging: staging,
        expectedSize: expectedSize,
        maximumFileSize: maximumFileSize
    )
}

private func validatedXcodeCloudArtifactSize(
    _ size: Int64?,
    maximumFileSize: Int64
) throws -> Int64 {
    guard maximumFileSize > 0 else {
        throw XcodeCloudError.invalidArtifact("the configured download size limit must be positive")
    }
    guard let size, size > 0 else {
        throw XcodeCloudError.invalidArtifact("Apple did not provide a positive artifact file size")
    }
    guard size <= maximumFileSize else {
        throw XcodeCloudError.invalidArtifact("the artifact exceeds the configured download size limit")
    }
    return size
}

private func validatedXcodeCloudArtifactURL(_ source: URL?) throws -> URL {
    guard let source,
          source.scheme?.lowercased() == "https",
          source.host != nil
    else {
        throw XcodeCloudError.invalidArtifact("Apple did not provide a valid HTTPS download URL")
    }
    return source
}

private func validatedXcodeCloudArtifactDestination(_ destination: URL) throws -> URL {
    guard destination.isFileURL else {
        throw XcodeCloudError.invalidArtifact("the output path must be a local file URL")
    }
    let standardizedDestination = destination.standardizedFileURL
    let fileName = standardizedDestination.lastPathComponent
    guard !fileName.isEmpty else {
        throw XcodeCloudError.invalidArtifact("the output path must include a file name")
    }
    let parent = standardizedDestination.deletingLastPathComponent()
        .resolvingSymlinksInPath()
        .standardizedFileURL
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory),
          isDirectory.boolValue
    else {
        throw XcodeCloudError.invalidArtifact("the output directory does not exist")
    }
    try validateXcodeCloudArtifactOutputDirectorySecurity(parent)
    let destination = parent.appendingPathComponent(fileName, isDirectory: false)
    guard !FileManager.default.fileExists(atPath: destination.path) else {
        throw XcodeCloudError.invalidArtifact("the output file already exists")
    }
    return destination
}

private func validateXcodeCloudArtifactOutputDirectorySecurity(_ parent: URL) throws {
    #if !os(Windows)
    let attributes = try FileManager.default.attributesOfItem(atPath: parent.path)
    guard let permissions = attributes[.posixPermissions] as? NSNumber else {
        throw XcodeCloudError.invalidArtifact("the output directory permissions could not be verified")
    }
    let mode = permissions.intValue
    let writableByOtherUsers = mode & 0o022 != 0
    let hasStickyBit = mode & 0o1000 != 0
    guard !writableByOtherUsers || hasStickyBit else {
        throw XcodeCloudError.invalidArtifact(
            "the output directory is writable by other users without the sticky bit"
        )
    }
    #endif
}

private func executeXcodeCloudArtifactDownload(
    _ plan: XcodeCloudArtifactDownloadPlan,
    transport: XcodeCloudArtifactDownloadTransport
) async throws -> URL {
    defer { try? FileManager.default.removeItem(at: plan.staging) }
    let output = try openSecureXcodeCloudArtifactStagingFile(plan.staging)
    defer { try? output.close() }
    let sink = XcodeCloudArtifactDownloadSink(
        output: output,
        expectedSize: plan.expectedSize,
        maximumFileSize: plan.maximumFileSize
    )
    try await runXcodeCloudArtifactTransfer(plan.source, transport: transport, sink: sink)
    try sink.verifyComplete()
    try publishXcodeCloudArtifact(plan, output: output)
    return plan.destination
}

private func openSecureXcodeCloudArtifactStagingFile(_ staging: URL) throws -> FileHandle {
    let fileManager = FileManager.default
    guard fileManager.createFile(
        atPath: staging.path,
        contents: nil,
        attributes: [.posixPermissions: 0o600]
    ) else {
        throw XcodeCloudError.invalidArtifact("a secure temporary output file could not be created")
    }
    do {
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: staging.path)
        return try FileHandle(forWritingTo: staging)
    } catch {
        throw XcodeCloudError.invalidArtifact("a secure temporary output file could not be opened")
    }
}

private func runXcodeCloudArtifactTransfer(
    _ source: URL,
    transport: XcodeCloudArtifactDownloadTransport,
    sink: XcodeCloudArtifactDownloadSink
) async throws {
    do {
        try await transport.run(source) { event in
            try sink.consume(event)
        }
    } catch is CancellationError {
        throw CancellationError()
    } catch let error as XcodeCloudError {
        throw error
    } catch {
        throw XcodeCloudError.artifactDownloadFailed(status: nil)
    }
}

private func publishXcodeCloudArtifact(
    _ plan: XcodeCloudArtifactDownloadPlan,
    output: FileHandle
) throws {
    do {
        try output.synchronize()
        try output.close()
    } catch {
        throw XcodeCloudError.invalidArtifact("the downloaded file could not be saved")
    }
    guard !FileManager.default.fileExists(atPath: plan.destination.path) else {
        throw XcodeCloudError.invalidArtifact("the output file already exists")
    }
    do {
        try FileManager.default.moveItem(at: plan.staging, to: plan.destination)
    } catch {
        throw XcodeCloudError.invalidArtifact("the downloaded file could not be saved")
    }
}

enum XcodeCloudArtifactDownloadEvent: Sendable {
    case response(statusCode: Int, contentLength: Int64?)
    case redirect(statusCode: Int)
    case bytes(Data)
}

struct XcodeCloudArtifactDownloadTransport: Sendable {
    var run: @Sendable (
        URL,
        @escaping @Sendable (XcodeCloudArtifactDownloadEvent) throws -> Void
    ) async throws -> Void

    static func live() -> Self {
        Self { source, consume in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.urlCredentialStorage = nil
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData

            let operation = XcodeCloudArtifactURLSessionOperation(consume: consume)
            try await operation.run(source: source, configuration: configuration)
        }
    }
}

private final class XcodeCloudArtifactDownloadSink: @unchecked Sendable {
    private let output: FileHandle
    private let expectedSize: Int64
    private let maximumFileSize: Int64
    private let lock = NSLock()
    private var receivedSize: Int64 = 0
    private var receivedResponse = false

    init(output: FileHandle, expectedSize: Int64, maximumFileSize: Int64) {
        self.output = output
        self.expectedSize = expectedSize
        self.maximumFileSize = maximumFileSize
    }

    func consume(_ event: XcodeCloudArtifactDownloadEvent) throws {
        lock.lock()
        defer { lock.unlock() }
        switch event {
        case .response(let statusCode, let contentLength):
            guard !receivedResponse else {
                throw XcodeCloudError.invalidArtifact("the artifact server returned multiple responses")
            }
            receivedResponse = true
            guard (200..<300).contains(statusCode) else {
                throw XcodeCloudError.artifactDownloadFailed(status: statusCode)
            }
            if let contentLength, contentLength > expectedSize || contentLength > maximumFileSize {
                throw XcodeCloudError.invalidArtifact(
                    "the artifact response exceeds Apple's metadata or the configured size limit"
                )
            }
        case .redirect:
            throw XcodeCloudError.invalidArtifact("artifact download redirects are not allowed")
        case .bytes(let data):
            guard receivedResponse else {
                throw XcodeCloudError.invalidArtifact("artifact bytes arrived before the HTTP response")
            }
            let (nextSize, overflow) = receivedSize.addingReportingOverflow(Int64(data.count))
            guard !overflow,
                  nextSize <= expectedSize,
                  nextSize <= maximumFileSize
            else {
                throw XcodeCloudError.invalidArtifact(
                    "the artifact download exceeded Apple's metadata or the configured size limit"
                )
            }
            do {
                try output.write(contentsOf: data)
            } catch {
                throw XcodeCloudError.invalidArtifact("the downloaded file could not be saved")
            }
            receivedSize = nextSize
        }
    }

    func verifyComplete() throws {
        lock.lock()
        defer { lock.unlock() }
        guard receivedResponse else {
            throw XcodeCloudError.artifactDownloadFailed(status: nil)
        }
        guard receivedSize == expectedSize else {
            throw XcodeCloudError.invalidArtifact("the downloaded file size does not match Apple's metadata")
        }
    }
}

private final class XcodeCloudArtifactURLSessionOperation: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let consume: @Sendable (XcodeCloudArtifactDownloadEvent) throws -> Void
    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var continuation: CheckedContinuation<Void, Error>?
    private var cancellationRequested = false
    private var completed = false

    init(consume: @escaping @Sendable (XcodeCloudArtifactDownloadEvent) throws -> Void) {
        self.consume = consume
    }

    func run(source: URL, configuration: URLSessionConfiguration) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                start(source: source, configuration: configuration, continuation: continuation)
            }
        } onCancel: {
            self.cancel()
        }
    }

    private func start(
        source: URL,
        configuration: URLSessionConfiguration,
        continuation: CheckedContinuation<Void, Error>
    ) {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        let task = session.dataTask(with: source)

        lock.lock()
        if cancellationRequested {
            completed = true
            lock.unlock()
            session.invalidateAndCancel()
            continuation.resume(throwing: CancellationError())
        } else {
            self.session = session
            self.task = task
            self.continuation = continuation
            lock.unlock()
            task.resume()
        }
    }

    private func cancel() {
        lock.lock()
        cancellationRequested = true
        lock.unlock()
        complete(throwing: CancellationError(), cancelTransfer: true)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let response = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            complete(throwing: XcodeCloudError.artifactDownloadFailed(status: nil), cancelTransfer: true)
            return
        }
        let contentLength = response.expectedContentLength >= 0 ? response.expectedContentLength : nil
        do {
            try consume(.response(
                statusCode: response.statusCode,
                contentLength: contentLength
            ))
            completionHandler(.allow)
        } catch {
            completionHandler(.cancel)
            complete(throwing: error, cancelTransfer: true)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        do {
            try consume(.bytes(data))
        } catch {
            complete(throwing: error, cancelTransfer: true)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
        do {
            try consume(.redirect(statusCode: response.statusCode))
            complete(
                throwing: XcodeCloudError.invalidArtifact("artifact download redirects are not allowed"),
                cancelTransfer: true
            )
        } catch {
            complete(throwing: error, cancelTransfer: true)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error == nil {
            complete()
        } else {
            complete(throwing: XcodeCloudError.artifactDownloadFailed(status: nil))
        }
    }

    private func complete(throwing error: Error? = nil, cancelTransfer: Bool = false) {
        lock.lock()
        guard !completed, let continuation else {
            lock.unlock()
            return
        }
        completed = true
        self.continuation = nil
        let session = self.session
        let task = self.task
        lock.unlock()

        if cancelTransfer {
            task?.cancel()
            session?.invalidateAndCancel()
        } else {
            session?.finishTasksAndInvalidate()
        }
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}

private actor AppStoreConnectXcodeCloudTransport {
    private static let baseURL = URL(string: "https://api.appstoreconnect.apple.com")!

    private let generator: ASCJWTGenerator
    private let httpClient: any HTTPClientProtocol

    init(key: ASCKey, httpClient: any HTTPClientProtocol) {
        self.generator = ASCJWTGenerator(key: key)
        self.httpClient = httpClient
    }

    func perform(_ cloudRequest: XcodeCloudRequest) async throws -> Data {
        guard var components = URLComponents(url: Self.baseURL, resolvingAgainstBaseURL: false) else {
            throw XcodeCloudError.api(status: 0, details: ["Could not construct the API request"])
        }
        components.path = cloudRequest.path
        components.queryItems = cloudRequest.queryItems.isEmpty ? nil : cloudRequest.queryItems
        guard let url = components.url else {
            throw XcodeCloudError.api(status: 0, details: ["Could not construct the API request"])
        }

        let method: HTTPRequest.Method = switch cloudRequest.method {
        case .get: .get
        case .post: .post
        }
        var request = HTTPRequest(method: method, url: url)
        request.headerFields[.authorization] = "Bearer \(try await generator.generate())"
        request.headerFields[.accept] = "application/json"
        if cloudRequest.body != nil {
            request.headerFields[.contentType] = "application/json"
        }

        let response: HTTPResponse
        let responseBody: Data
        do {
            (response, responseBody) = try await httpClient.makeRequest(request, body: cloudRequest.body)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw XcodeCloudError.api(status: 0, details: ["Network request failed"])
        }

        guard (200..<300).contains(response.status.code) else {
            let error = try? JSONDecoder().decode(APIErrorResponse.self, from: responseBody)
            let details = error?.errors.map { item in
                XcodeCloudError.sanitize([item.code, item.title, item.detail]
                    .compactMap { $0 }
                    .joined(separator: ": "))
            } ?? []
            throw XcodeCloudError.api(status: response.status.code, details: details)
        }
        return responseBody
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
