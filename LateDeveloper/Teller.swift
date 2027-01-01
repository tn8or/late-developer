import Foundation
import Rules
import SwiftUI
import UserNotifications

/// Remembers when the user was told, so it happens at most once a day.
struct TellingPlan: Codable, Equatable {
    enum Change: Equatable {
        case tell(at: Int64), cancel, keep
    }

    private(set) var lastTold: Int64?
    private(set) var planned: Int64?
    /// The suggestions that the last and the planned one are about.
    private(set) var toldAbout: String?
    private(set) var plannedAbout: String?

    /// `next` is the find to tell about, and `opens` is when it may be shown.
    /// With `onlyOnce` the same one is never mentioned again. Without it there may be a reminder every day.
    mutating func update(now: Moment, next: String?, opens: Int64 = .min, onlyOnce: Bool = false) -> Change {
        if let time = planned, time <= now.seconds {
            lastTold = time
            toldAbout = plannedAbout
            planned = nil
        }
        let next = onlyOnce && next == toldAbout ? nil : next
        let earliest = Moment(seconds: max(now.seconds, opens), offset: now.offset)
        let time = Notifier.time(now: earliest, lastNotified: lastTold, hasSomethingReady: next != nil).map { max($0, now.seconds + 2) }
        // It is on its way already, and putting it off could go on for ever. What it says may change, and it may come sooner.
        if let planned, let next, planned >= opens, planned <= time ?? .max {
            if next == plannedAbout { return .keep }
            plannedAbout = next
            return .tell(at: planned)
        }
        guard let time else {
            defer { planned = nil }
            return planned == nil ? .keep : .cancel
        }
        planned = time
        plannedAbout = next
        return .tell(at: time)
    }
}

/// Tells the user when something is ready to look at.
@MainActor
final class Teller {
    static let shared = Teller()

    private static let id = "ready"
    private static let key = "tellingPlan"
    private var isBusy = false

    private var isInFront: Bool {
        #if os(macOS)
        NSApp.isActive
        #else
        UIApplication.shared.applicationState == .active
        #endif
    }

    func tell(from darkroom: Darkroom?) async {
        // With the app open there is nothing to tell, and several steps may finish at the same time.
        guard let darkroom, !isBusy, !isInFront else { return }
        isBusy = true
        defer { isBusy = false }

        let next = await darkroom.upcoming(asked: false)   // whoever shared a photo knows about it
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        var plan = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(TellingPlan.self, from: $0) } ?? TellingPlan()
        let now = Int64(Date.now.timeIntervalSince1970)
        let change = plan.update(
            now: Moment(seconds: now, offset: TimeZone.current.secondsFromGMT()), next: next?.suggestion.id,
            opens: next?.opens ?? .min, onlyOnce: Pace.here == .mac
        )
        UserDefaults.standard.set(try? JSONEncoder().encode(plan), forKey: Self.key)
        switch change {
        case .keep: break
        case .cancel: center.removePendingNotificationRequests(withIdentifiers: [Self.id])
        case .tell(let time):
            guard let next else { return }
            let content = await content(for: next.suggestion, in: darkroom)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, Double(time - now)), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.id, content: content, trigger: trigger))
        }
    }

    private func content(for suggestion: Suggestion, in darkroom: Darkroom) async -> UNNotificationContent {
        let words = await darkroom.found(suggestion, inNotification: true)
        let content = UNMutableNotificationContent()
        content.title = words.title
        content.body = words.line
        content.sound = .default
        if let photo = suggestion.photos.first(where: { $0.recipe != nil }),
           let image = thumbnail(of: await darkroom.preview(of: photo.photo, in: suggestion), longestSide: 600),
           let data = jpeg(image, quality: 0.8) {
            // The system moves the file to its own store.
            let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
            if (try? data.write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)) != nil {
                content.attachments = [try? UNNotificationAttachment(identifier: "photo", url: file)].compactMap { $0 }
            }
        }
        return content
    }
}
