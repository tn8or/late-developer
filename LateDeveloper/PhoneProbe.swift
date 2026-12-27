import Foundation
#if os(iOS)
import AVFAudio
import UIKit

extension PhoneState {
    @MainActor static func current() -> PhoneState {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return PhoneState(
            batteryLevel: device.batteryLevel < 0 ? nil : Double(device.batteryLevel),
            onPower: device.batteryState == .charging || device.batteryState == .full,
            // Protected files become unavailable shortly after the phone locks.
            locked: !UIApplication.shared.isProtectedDataAvailable,
            thermal: ProcessInfo.processInfo.thermalState.name,
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            audioOutput: outputs.map { "\($0.portType.rawValue): \($0.portName)" }.joined(separator: " + "),
            inCar: outputs.contains { $0.portType == .carAudio },
            system: device.systemVersion)
    }
}
#endif

extension ProcessInfo.ThermalState {
    var name: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}
