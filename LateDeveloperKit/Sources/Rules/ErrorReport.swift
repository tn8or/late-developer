/// Exactly what is sent when the user sends an error to the developer, and all of it.
public struct ErrorReport: Codable, Equatable, Sendable {
    public var version = 1
    public var platform: Report.Platform
    /// Apple's own code for the model, such as "iPhone13,2".
    public var model: String
    public var system: String
    /// The app's version, such as "1.2".
    public var app: String
    public var build: String
    /// What the app was doing and what went wrong, as in the log. Never which photos, where they were taken or who is in them.
    public var text: String

    public init(_ text: String, platform: Report.Platform, model: String, system: String, app: String, build: String) {
        self.platform = platform
        self.model = model
        self.system = system
        self.app = app
        self.build = build
        self.text = Self.plain(text)
    }

    /// As the website takes it: one line of plain letters, and not too long. The log is in English, so nothing much is lost.
    static func plain(_ text: String) -> String {
        String(text.unicodeScalars.prefix(4_000).map { (32...126).contains($0.value) ? Character($0) : "?" })
    }
}
