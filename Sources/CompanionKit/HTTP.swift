import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPResponse: Sendable {
    public var status: Int
    public var body: Data
    public var headers: [String: String]

    public init(status: Int, body: Data, headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.headers = headers
    }
}

/// Everything the app reads from the internet goes through here, so tests can answer instead.
public protocol HTTPLoading: Sendable {
    func load(_ request: URLRequest) async throws -> HTTPResponse
}

public struct ServiceError: LocalizedError, Equatable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Doesn't follow redirects: where one points to is the answer (Simkl's ID lookup).
public final class WebLoader: NSObject, HTTPLoading, URLSessionTaskDelegate, @unchecked Sendable {
    public static let userAgent = "nuvio-companion/0.1"
    private var session: URLSession!

    public override init() {
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.httpAdditionalHeaders = ["User-Agent": Self.userAgent]
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    public func load(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ServiceError("No answer from \(request.url?.host ?? "the server")") }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String { headers[name.lowercased()] = value }
        }
        return HTTPResponse(status: http.statusCode, body: data, headers: headers)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(response.url?.path == "/redirect" ? nil : request)
    }
}

/// Decodes a value that some services send as a number and some as text.
struct Loose: Decodable {
    let text: String?
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let string = try? value.decode(String.self) {
            text = string.isEmpty ? nil : string
        } else if let int = try? value.decode(Int.self) {
            text = String(int)
        } else if let double = try? value.decode(Double.self) {
            text = String(format: "%.1f", double)
        } else {
            text = nil
        }
    }
    var int: Int? { text.flatMap { Int($0) } }
}

/// Decodes a list and leaves out the entries that can't be read.
struct Lossy<Element: Decodable>: Decodable {
    let items: [Element]
    private struct Skip: Decodable {}
    init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        var items: [Element] = []
        while !list.isAtEnd {
            if let item = try? list.decode(Element.self) { items.append(item) } else { _ = try list.decode(Skip.self) }
        }
        self.items = items
    }
}

enum Dates {
    static func parse(_ text: String?) -> Date? {
        guard let text else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}
