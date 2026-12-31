import Foundation
import XCTest
@testable import CompanionKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Answers requests from a list, and keeps what was asked.
final class FakeWeb: HTTPLoading, @unchecked Sendable {
    typealias Answer = (URLRequest) -> HTTPResponse?
    private let lock = NSLock()
    private var answer: Answer
    private var requests: [URLRequest] = []

    init(_ answer: @escaping Answer) { self.answer = answer }

    func load(_ request: URLRequest) async throws -> HTTPResponse {
        try lock.withLock {
            requests.append(request)
            guard let response = answer(request) else { throw ServiceError("Unexpected request: \(request.url!)") }
            return response
        }
    }

    func asked() -> [URLRequest] { lock.withLock { requests } }
    func paths() -> [String] { asked().map { $0.url!.path } }
}

final class MemoryTokens: SimklTokenStore, @unchecked Sendable {
    var token: SimklToken?
    init(_ token: SimklToken? = nil) { self.token = token }
    func load() -> SimklToken? { token }
    func save(_ token: SimklToken?) { self.token = token }
}

func json(_ text: String, _ status: Int = 200) -> HTTPResponse { HTTPResponse(status: status, body: Data(text.utf8)) }

func query(_ request: URLRequest, _ name: String) -> String? {
    URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
}

func form(_ request: URLRequest) -> [String: String] {
    var parts = URLComponents()
    parts.percentEncodedQuery = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    return Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
}

func assertThrows<T>(_ expected: some Error & Equatable, _ body: () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async {
    do {
        _ = try await body()
        XCTFail("Expected \(expected)", file: file, line: line)
    } catch {
        XCTAssertEqual("\(error)", "\(expected)", file: file, line: line)
    }
}
