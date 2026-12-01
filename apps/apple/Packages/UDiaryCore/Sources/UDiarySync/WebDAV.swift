import Foundation

public struct WebDAVConfiguration: Codable, Equatable, Sendable {
    public var baseURL: URL
    public var username: String
    public var password: String
    /// Path inside the WebDAV root, e.g. `UDiary/v1`.
    public var rootPath: String

    public init(
        baseURL: URL = URL(string: "https://dav.jianguoyun.com/dav/")!,
        username: String,
        password: String,
        rootPath: String = "UDiary/v1"
    ) {
        self.baseURL = baseURL
        self.username = username
        self.password = password
        self.rootPath = rootPath
    }
}

public struct WebDAVItem: Sendable, Equatable {
    public var path: String
    public var isDirectory: Bool
    public var contentLength: Int?
    public var lastModified: Date?
    public var etag: String?

    public init(path: String, isDirectory: Bool, contentLength: Int? = nil, lastModified: Date? = nil, etag: String? = nil) {
        self.path = path
        self.isDirectory = isDirectory
        self.contentLength = contentLength
        self.lastModified = lastModified
        self.etag = etag
    }
}

public struct WebDAVResponse: Sendable {
    public var data: Data
    public var etag: String?
    public var serverDate: Date?
    public var statusCode: Int

    public init(data: Data, etag: String?, serverDate: Date?, statusCode: Int) {
        self.data = data
        self.etag = etag
        self.serverDate = serverDate
        self.statusCode = statusCode
    }
}

public enum WebDAVError: Error, CustomStringConvertible, Sendable {
    case unauthorized
    case preconditionFailed
    case rateLimited(retryAfter: TimeInterval?)
    case http(status: Int, message: String)
    case invalidResponse(String)

    public var description: String {
        switch self {
        case .unauthorized: return "WebDAV authentication failed"
        case .preconditionFailed: return "WebDAV precondition failed"
        case let .rateLimited(after):
            let seconds = after.map { String($0) } ?? "unknown"
            return "WebDAV rate limited (retry after \(seconds)s)"
        case let .http(status, message): return "WebDAV HTTP \(status): \(message)"
        case let .invalidResponse(message): return "Invalid WebDAV response: \(message)"
        }
    }

    public var isRetryable: Bool {
        switch self {
        case .rateLimited:
            return true
        case let .http(status, _):
            return status == 500 || status == 502 || status == 503 || status == 504 || status == 408
        default:
            return false
        }
    }
}

public protocol WebDAVClient: Sendable {
    func ensureDirectory(_ path: String) async throws
    func get(_ path: String) async throws -> WebDAVResponse?
    func put(_ data: Data, to path: String, ifMatch: String?) async throws -> String?
    func delete(_ path: String) async throws
    func list(_ path: String) async throws -> [WebDAVItem]
    func testConnection() async throws
}

public final class HTTPWebDAVClient: WebDAVClient, @unchecked Sendable {
    private let configuration: WebDAVConfiguration
    private let session: URLSession
    private let ensuredLock = NSLock()
    private var ensuredDirectories: Set<String> = []

    public init(configuration: WebDAVConfiguration, session: URLSession? = nil) {
        self.configuration = configuration
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 120
            config.httpMaximumConnectionsPerHost = 4
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }
    }

    public func testConnection() async throws {
        _ = try await list(configuration.rootPath)
    }

    public func ensureDirectory(_ path: String) async throws {
        var components: [String] = []
        for component in path.split(separator: "/") {
            components.append(String(component))
            let current = components.joined(separator: "/")

            let known = ensuredLock.withLock { ensuredDirectories.contains(current) }
            if known { continue }

            var request = try makeRequest(method: "MKCOL", path: current)
            request.setValue("0", forHTTPHeaderField: "Content-Length")
            let (_, response) = try await perform(request, allow: [201, 200, 204, 301, 302, 405, 409])
            _ = response

            _ = ensuredLock.withLock { ensuredDirectories.insert(current) }
        }
    }

    public func get(_ path: String) async throws -> WebDAVResponse? {
        let request = try makeRequest(method: "GET", path: path)
        do {
            let (data, response) = try await perform(request, allow: [200])
            return WebDAVResponse(
                data: data,
                etag: response.value(forHTTPHeaderField: "ETag"),
                serverDate: Self.date(from: response),
                statusCode: response.statusCode
            )
        } catch let error as WebDAVError {
            if case let .http(status, _) = error, status == 404 { return nil }
            throw error
        }
    }

    public func put(_ data: Data, to path: String, ifMatch: String?) async throws -> String? {
        var request = try makeRequest(method: "PUT", path: path)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        if let ifMatch {
            request.setValue(ifMatch, forHTTPHeaderField: "If-Match")
        }
        request.httpBody = data
        let (_, response) = try await perform(request, allow: [200, 201, 204])
        return response.value(forHTTPHeaderField: "ETag")
    }

    public func delete(_ path: String) async throws {
        let request = try makeRequest(method: "DELETE", path: path)
        _ = try await perform(request, allow: [200, 204, 404])
    }

    public func list(_ path: String) async throws -> [WebDAVItem] {
        var request = try makeRequest(method: "PROPFIND", path: path)
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(
            """
            <?xml version="1.0" encoding="utf-8"?>
            <d:propfind xmlns:d="DAV:">
              <d:prop>
                <d:resourcetype/>
                <d:getcontentlength/>
                <d:getlastmodified/>
                <d:getetag/>
              </d:prop>
            </d:propfind>
            """.utf8
        )
        let (data, _) = try await perform(request, allow: [207])
        let parser = PropFindParser()
        return try parser.parse(data)
    }

    // MARK: - Request plumbing

    private func makeRequest(method: String, path: String) throws -> URLRequest {
        guard let url = Self.url(base: configuration.baseURL, path: path) else {
            throw WebDAVError.invalidResponse("bad path \(path)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        let credential = "\(configuration.username):\(configuration.password)"
        let encoded = Data(credential.utf8).base64EncodedString()
        request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
        request.setValue("UDiary/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func perform(_ request: URLRequest, allow: Set<Int>) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw WebDAVError.invalidResponse(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw WebDAVError.invalidResponse("not an HTTP response")
        }
        if allow.contains(http.statusCode) {
            return (data, http)
        }
        switch http.statusCode {
        case 401, 403:
            throw WebDAVError.unauthorized
        case 412:
            throw WebDAVError.preconditionFailed
        case 429:
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw WebDAVError.rateLimited(retryAfter: retryAfter)
        default:
            let message = String(decoding: data.prefix(400), as: UTF8.self)
            throw WebDAVError.http(status: http.statusCode, message: message)
        }
    }

    static func url(base: URL, path: String) -> URL? {
        var url = base
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component), isDirectory: false)
        }
        return url
    }

    static func date(from response: HTTPURLResponse) -> Date? {
        guard let raw = response.value(forHTTPHeaderField: "Date") else { return nil }
        return httpDateFormatter.date(from: raw)
    }

    private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()
}

// MARK: - PROPFIND parsing

private final class PropFindParser: NSObject, XMLParserDelegate {
    private struct Item {
        var href: String = ""
        var isDirectory = false
        var contentLength: Int?
        var lastModified: Date?
        var etag: String?
    }

    private var items: [Item] = []
    private var current: Item?
    private var currentElement = ""
    private var text = ""

    func parse(_ data: Data) throws -> [WebDAVItem] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() else {
            throw WebDAVError.invalidResponse("PROPFIND XML parse failed")
        }
        return items.map {
            WebDAVItem(
                path: $0.href,
                isDirectory: $0.isDirectory,
                contentLength: $0.contentLength,
                lastModified: $0.lastModified,
                etag: $0.etag
            )
        }
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = elementName.lowercased()
        currentElement = name
        text = ""
        switch name {
        case "response":
            current = Item()
        case "collection":
            current?.isDirectory = true
        case "resourcetype":
            current?.isDirectory = false
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = elementName.lowercased()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "href":
            current?.href = trimmed
        case "getcontentlength":
            current?.contentLength = Int(trimmed)
        case "getlastmodified":
            current?.lastModified = HTTPDate.parse(trimmed)
        case "getetag":
            current?.etag = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        case "response":
            if let current {
                items.append(current)
            }
            current = nil
        default:
            break
        }
        text = ""
    }
}

enum HTTPDate {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    static func parse(_ raw: String) -> Date? {
        formatter.date(from: raw)
    }
}
