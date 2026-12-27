#if os(macOS)
import CoreGraphics
import Foundation
import IOKit.ps

extension PhoneState {
    @MainActor static func current() -> PhoneState {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return PhoneState(
            batteryLevel: batteryLevel,
            onPower: isOnPower,
            // Apple doesn't document this key. If it goes away, the log only loses whether the Mac was locked.
            locked: session?["CGSSessionScreenIsLocked"] as? Bool ?? false,
            thermal: ProcessInfo.processInfo.thermalState.name,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            audioOutput: "", inCar: false,
            system: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)")
    }

    /// A Mac without a battery is always on power.
    private static var isOnPower: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return source == kIOPSACPowerValue
    }

    private static var batteryLevel: Double? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let facts = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  facts[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = facts[kIOPSCurrentCapacityKey] as? Double, let full = facts[kIOPSMaxCapacityKey] as? Double, full > 0
            else { continue }
            return level / full
        }
        return nil
    }
}
#endif
