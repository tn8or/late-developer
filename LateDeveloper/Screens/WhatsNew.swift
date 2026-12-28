import SwiftUI

/// What is new since the last build for external testers. The TestFlight workflow puts the list in the app
/// (docs/changelog/README.md), so a build from Xcode has none.
struct WhatsNew: Decodable, Equatable {
    struct Change: Decodable, Equatable {
        let da: String
        let en: String
    }

    /// The build it counts from.
    let since: String
    /// Newest first.
    let changes: [Change]

    /// In the language the rest of the app is in.
    var lines: [String] {
        let isDanish = Bundle.main.preferredLocalizations.first?.hasPrefix("da") == true
        return changes.map { isDanish ? $0.da : $0.en }
    }

    init?(_ data: Data?) {
        guard let data, let list = try? JSONDecoder().decode(WhatsNew.self, from: data), !list.changes.isEmpty else { return nil }
        self = list
    }

    /// Nil outside test builds, and when there is nothing to tell.
    static func inThisBuild() async -> WhatsNew? {
        #if DEBUG
        if isSample { return WhatsNew(Data(sample.utf8)) }
        #endif
        guard await TestBuild.isThisOne() else { return nil }
        return WhatsNew(Bundle.main.url(forResource: "WhatsNew", withExtension: "json").flatMap { try? Data(contentsOf: $0) })
    }

    #if DEBUG
    /// For screenshots, with -whatsNew as the last argument.
    static var isSample: Bool { ProcessInfo.processInfo.arguments.contains("-whatsNew") }

    private static let sample = """
        {"since": "115", "changes": [
            {"da": "Dodge kan nu lære, hvem der er på billederne, hvis du siger ja til det.", "en": "Dodge can now learn who is in the photos, if you say yes to it."},
            {"da": "De næste billeder hænger til tørre på en snor.", "en": "The next finds hang on a drying line."},
            {"da": "Mørke ansigter bliver ikke lysnet for meget.", "en": "Dark faces are no longer lifted too much."}]}
        """
    #endif
}

/// Which build's news the user has seen.
struct SeenNews {
    static let key = "whatsNewSeen"
    var defaults = UserDefaults.standard
    var build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""

    var isSeen: Bool { defaults.string(forKey: Self.key) == build }
    func markSeen() { defaults.set(build, forKey: Self.key) }
}

extension View {
    /// Shows the news by itself the first time a new build is opened, when nothing else is going on.
    func tellsWhatsNew(on screen: DarkroomModel.Screen) -> some View { modifier(TellWhatsNew(screen: screen)) }
}

private struct TellWhatsNew: ViewModifier {
    private enum Moment { case firstMeeting, quiet, busy }

    let screen: DarkroomModel.Screen
    @State private var news: WhatsNew?
    @State private var isOpen = false

    func body(content: Content) -> some View {
        content
            .task(id: moment) {
                switch moment {
                case .busy: break
                // Everything is new to someone who has just got the app.
                case .firstMeeting: if RootView.isRealThing { SeenNews().markSeen() }
                case .quiet:
                    guard !SeenNews().isSeen || !RootView.isRealThing, let found = await WhatsNew.inThisBuild(), !Task.isCancelled else { return }
                    news = found
                    isOpen = true
                    if RootView.isRealThing { SeenNews().markSeen() }
                }
            }
            // A photo was just shared to the app, and that is what the user came for.
            .onChange(of: screen == .taking) { _, isTaking in if isTaking { isOpen = false } }
            .sheet(isPresented: $isOpen) { if let news { WhatsNewView(news: news) } }
    }

    private var moment: Moment {
        switch screen {
        case .welcome: .firstMeeting
        case .working, .nothing, .drying, .found: .quiet
        default: .busy
        }
    }
}

/// Opens the same list again, from More.
struct WhatsNewRow: View {
    @State private var news: WhatsNew?
    @State private var isOpen = false

    var body: some View {
        Section {
            if news != nil {
                Button { isOpen = true } label: { Text("What’s new", tableName: "WhatsNew") }
            }
        }
        .task { news = await WhatsNew.inThisBuild() }
        .sheet(isPresented: $isOpen) { if let news { WhatsNewView(news: news) } }
    }
}

struct WhatsNewView: View {
    let news: WhatsNew
    private let room = Room.quiet
    private let shape = RoundedRectangle(cornerRadius: 20)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("What’s new", tableName: "WhatsNew").asHeadline()
                Text("Here’s what has changed since build \(news.since).", tableName: "WhatsNew").font(.reading).padding(.bottom, 8)
                ForEach(Array(news.lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line)
                        .font(.reading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background { shape.fill(.white) }
                        .overlay { shape.strokeBorder(Color.ink, lineWidth: 3) }
                }
                Dodge(mood: .ready).frame(height: 125).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 8)
            }
            .padding(.horizontal, 24)
            .padding(.top, 60)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            // It goes on below the last of the content, for when there is more room than that.
            .background(alignment: .bottom) { room.floor.frame(height: 860).offset(y: 800) }
        }
        .overlay(alignment: .topTrailing) {
            CornerButton(title: "Done", symbol: "xmark") { dismiss() }.keyboardShortcut(.cancelAction).padding([.top, .trailing], 8)
        }
        .foregroundStyle(room.text)
        .background(room.wall.ignoresSafeArea())
        .preferredColorScheme(.light)
        #if os(macOS)
        .frame(width: 460, height: 640)
        #endif
    }
}
