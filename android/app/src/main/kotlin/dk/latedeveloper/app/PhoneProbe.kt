package dk.latedeveloper.app

import android.app.KeyguardManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import androidx.car.app.connection.CarConnection
import dk.latedeveloper.log.PhoneState

/** Reads the state of the phone. Create it on the main thread. */
class PhoneProbe(private val context: Context) {
    @Volatile private var carConnection = CarConnection.CONNECTION_TYPE_NOT_CONNECTED

    init {
        // Observed for as long as the process lives, so a run always has the latest answer.
        CarConnection(context).type.observeForever { carConnection = it }
    }

    fun current(): PhoneState {
        val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val power = context.getSystemService(PowerManager::class.java)
        return PhoneState(
            batteryLevel = if (level >= 0 && scale > 0) level.toDouble() / scale else null,
            onPower = (battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0,
            locked = context.getSystemService(KeyguardManager::class.java).isKeyguardLocked,
            screenOn = power.isInteractive,
            thermal = thermalName(power.currentThermalStatus),
            lowPowerMode = power.isPowerSaveMode,
            audioOutput = audioOutput(),
            inCar = carConnection != CarConnection.CONNECTION_TYPE_NOT_CONNECTED,
            standbyBucket = bucketName(context.getSystemService(UsageStatsManager::class.java).appStandbyBucket),
            system = "${Build.VERSION.RELEASE} (${Build.VERSION.INCREMENTAL})",
        )
    }

    /** What is connected besides the phone's own speakers. Also names a car on plain Bluetooth. */
    private fun audioOutput(): String =
        context.getSystemService(AudioManager::class.java).getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .mapNotNull { device -> kind(device.type)?.let { "$it: ${device.productName}" } }
            .distinct()
            .joinToString(" + ")

    private fun kind(type: Int): String? = when (type) {
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER -> "bluetooth"
        AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_ACCESSORY -> "usb"
        AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "wired"
        AudioDeviceInfo.TYPE_BUS -> "car"
        else -> null
    }

    private fun thermalName(status: Int) = when (status) {
        PowerManager.THERMAL_STATUS_NONE -> "none"
        PowerManager.THERMAL_STATUS_LIGHT -> "light"
        PowerManager.THERMAL_STATUS_MODERATE -> "moderate"
        PowerManager.THERMAL_STATUS_SEVERE -> "severe"
        PowerManager.THERMAL_STATUS_CRITICAL -> "critical"
        PowerManager.THERMAL_STATUS_EMERGENCY -> "emergency"
        PowerManager.THERMAL_STATUS_SHUTDOWN -> "shutdown"
        else -> "unknown $status"
    }

    private fun bucketName(bucket: Int) = when (bucket) {
        UsageStatsManager.STANDBY_BUCKET_ACTIVE -> "active"
        UsageStatsManager.STANDBY_BUCKET_WORKING_SET -> "working set"
        UsageStatsManager.STANDBY_BUCKET_FREQUENT -> "frequent"
        UsageStatsManager.STANDBY_BUCKET_RARE -> "rare"
        UsageStatsManager.STANDBY_BUCKET_RESTRICTED -> "restricted"
        else -> "bucket $bucket"
    }
}
