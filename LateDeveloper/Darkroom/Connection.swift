import Network

/// Whether the app may fetch photos from iCloud by itself. Not on mobile data, a personal hotspot or in Low Data Mode.
@Sendable func connectionIsFree() async -> Bool {
    for await path in NWPathMonitor() { return path.status == .satisfied && !path.isExpensive && !path.isConstrained }
    return false
}
