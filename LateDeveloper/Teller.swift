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

    /// With `newest`, when the newest was found, the same suggestion is only mentioned once. Without it there may be a reminder every day.
    mutating func update(now: Moment, hasSomethingReady: Bool, newest: Int64? = nil) -> Change {
        if let time = planned, time <= now.seconds {
            lastTold = time
            planned = nil
        }
        let hasSomethingReady = hasSomethingReady && (newest ?? .max) > (lastTold ?? .min)
        // It is on its way already, and moving it could put it off for ever.
        if planned != nil, hasSomethingReady { return .keep }
        guard let time = Notifier.time(now: now, lastNotified: lastTold, hasSomethingReady: hasSomethingReady) else {
            defer { planned = nil }
            return planned == nil ? .keep : .cancel
        }
        planned = max(time, now.seconds + 2)
        return .tell(at: planned!)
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

        let next = await darkroom.suggestions.filter { $0.kind != .asked }.unseen(at: .now)   // whoever shared a photo knows about it
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        var plan = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(TellingPlan.self, from: $0) } ?? TellingPlan()
        let now = Int64(Date.now.timeIntervalSince1970)
        let change = plan.update(
            now: Moment(seconds: now, offset: TimeZone.current.secondsFromGMT()), hasSomethingReady: next != nil,
            newest: Pace.here == .mac ? next?.createdAt : nil
        )
        UserDefaults.standard.set(try? JSONEncoder().encode(plan), forKey: Self.key)
        switch change {
        case .keep: break
        case .cancel: center.removePendingNotificationRequests(withIdentifiers: [Self.id])
        case .tell(let time):
            guard let next else { return }
            let content = await content(for: next, in: darkroom)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, Double(time - now)), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.id, content: content, trigger: trigger))
        }
    }

    private func content(for suggestion: Suggestion, in darkroom: Darkroom) async -> UNNotificationContent {
        let words = await darkroom.found(suggestion)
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
