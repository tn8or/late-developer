import Foundation
import Rules
import Testing
@testable import LateDeveloper

/// Answers instead of a server, and keeps what it was asked.
private final class FakeServer: URLProtocol {
    nonisolated(unsafe) static var status = 204
    nonisolated(unsafe) static var request: URLRequest?
    nonisolated(unsafe) static var body = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.request = request
        Self.body = request.httpBody ?? request.httpBodyStream.map(read) ?? Data()
        guard let url = request.url, let answer = HTTPURLResponse(url: url, statusCode: Self.status, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4_096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data += buffer[..<count] }
        return data
    }
}

@Suite(.serialized)
struct StatisticsMailTests {
    private let mail = StatisticsMail(address: URL(string: "https://example.com/statistics")!, configuration: {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return configuration
    })
    private let report = Report(Statistics(), platform: .iphone, app: "1.2")

    @Test func sendsTheReportAndNothingAboutThePhone() async throws {
        FakeServer.status = 204
        #expect(await mail.send(report))
        let request = try #require(FakeServer.request)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "LateDeveloper")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "*")
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(try JSONDecoder().decode(Report.self, from: FakeServer.body) == report)
    }

    @Test(arguments: [200, 302, 400, 429, 500]) func onlyOneAnswerMeansReceived(status: Int) async {
        FakeServer.status = status
        #expect(await !mail.send(report))
    }

    @Test func aDebugBuildHasNowhereToSend() { #expect(StatisticsMail.toUs == nil && StatisticsMail.errors == nil) }

    @Test func onlyTheNumbersOfTheVersionAreSent() {
        #expect(StatisticsMail.version("0.1") == "0.1")
        #expect(StatisticsMail.version("1.2.3-beta") == "1.2.3")
        #expect(StatisticsMail.version("beta") == nil)
    }
}
