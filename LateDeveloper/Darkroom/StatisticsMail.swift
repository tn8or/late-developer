import Foundation
import Rules

/// Sends a report, and nothing else. This is the only place where the app itself uses the network.
struct StatisticsMail: Sendable {
    /// Nil in a debug build and in tests, so they never send anything.
    static var toUs: StatisticsMail? {
        #if DEBUG
        nil
        #else
        URL(string: "https://latedeveloper.dk/statistics").map { StatisticsMail(address: $0) }
        #endif
    }

    var address: URL
    /// Without anything stored between reports, such as cookies.
    var configuration: @Sendable () -> URLSessionConfiguration = { .ephemeral }

    /// Whether it was received.
    func send(_ report: some Encodable) async -> Bool {
        guard let body = try? JSONEncoder().encode(report) else { return false }
        let settings = configuration()
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 20
        settings.timeoutIntervalForResource = 30

        var request = URLRequest(url: address)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The system's own would tell its version and the user's language.
        request.setValue("LateDeveloper", forHTTPHeaderField: "User-Agent")
        request.setValue("*", forHTTPHeaderField: "Accept-Language")

        let session = URLSession(configuration: settings, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.upload(for: request, from: body) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 204
    }

    /// The two or three numbers at the start of the app's version, or nil if it has none.
    static func version(_ name: String) -> String? {
        name.range(of: #"^\d+\.\d+(\.\d+)?"#, options: .regularExpression).map { String(name[$0]) }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

extension Darkroom {
    /// Sends the anonymous statistics to us, if it is time or `rightAway`.
    func sendStatistics(rightAway: Bool = false) async {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard let mail = StatisticsMail.toUs, let version = name.flatMap(StatisticsMail.version) else { return }
        #if os(macOS)
        let platform = Report.Platform.mac
        #else
        let platform = await Here.isPad ? Report.Platform.ipad : .iphone
        #endif
        try? await sendStatistics(from: platform, app: version, rightAway: rightAway) { await mail.send($0) }
    }
}
