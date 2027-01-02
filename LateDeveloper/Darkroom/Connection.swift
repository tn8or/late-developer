import Foundation
import Network

/// Whether the app may fetch photos from iCloud by itself. Never in Low Data Mode, and only on mobile data or a personal hotspot
/// if the user has allowed it.
@Sendable func connectionIsFree() async -> Bool {
    let onlyOnWiFi = WiFi.isRequired(in: .standard)
    for await path in NWPathMonitor() {
        return path.status == .satisfied && !path.isConstrained && !(onlyOnWiFi && path.isExpensive)
    }
    return false
}

/// The user's choice under More. Kept on this device.
enum WiFi {
    private static let key = "mayUseMobileData"

    static func isRequired(in defaults: UserDefaults) -> Bool { !defaults.bool(forKey: key) }
    static func require(_ isRequired: Bool, in defaults: UserDefaults) { defaults.set(!isRequired, forKey: key) }
}

/// Bytes received by this device since it started, by all apps, on Wi-Fi, cable and mobile data. It starts over now and then,
/// so only the difference between two of them says anything. Apple doesn't tell how much a photo from iCloud takes.
@Sendable func bytesReceived() -> UInt32 {
    var first: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&first) == 0 else { return 0 }
    defer { freeifaddrs(first) }
    var sum: UInt32 = 0, next = first
    while let here = next {
        let name = String(cString: here.pointee.ifa_name)
        if here.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), name.hasPrefix("en") || name.hasPrefix("pdp_ip"),
           let data = here.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
            sum &+= data.pointee.ifi_ibytes
        }
        next = here.pointee.ifa_next
    }
    return sum
}
