package com.example.safesolo

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import android.util.Log
import androidx.core.content.ContextCompat
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.charset.StandardCharsets
import java.util.UUID

/**
 * Dual-role BLE GATT Server + 16-byte Connectionless ServiceData Advertiser
 * enabling genuine phone-to-phone offline SOS store-and-forward relay (A53 <-> A71).
 */
object BleMeshGattManager {
    private const val TAG = "BleMeshGatt"
    val SERVICE_UUID: UUID = UUID.fromString("0000FE9F-0000-1000-8000-00805F9B34FB")
    val CHAR_SOS_UUID: UUID = UUID.fromString("0000FE91-0000-1000-8000-00805F9B34FB")

    private var advertiser: BluetoothLeAdvertiser? = null
    private var gattServer: BluetoothGattServer? = null
    private var advertiseCallback: AdvertiseCallback? = null
    private var latestPayloadJsonBytes: ByteArray = "{}".toByteArray(StandardCharsets.UTF_8)
    @Volatile
    var isAdvertising = false
        private set

    fun hasBlePermissions(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_ADVERTISE) == PackageManager.PERMISSION_GRANTED &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    /**
     * Compact 16-byte binary beacon frame fitting within legacy 31-byte BLE Advertising payload:
     *   [0..3]   victimHash (4B)
     *   [4..7]   lat * 1e5 (int32 LE)
     *   [8..11]  lng * 1e5 (int32 LE)
     *   [12]     heartRate (uint8)
     *   [13]     spO2 (uint8)
     *   [14]     ttl (uint8)
     *   [15]     incidentCode (uint8: 1=SOS, 2=FALL, 3=CPR, 4=DURESS)
     */
    fun encodeCompactBeacon(
        victimId: String,
        lat: Double,
        lng: Double,
        heartRate: Int,
        spO2: Int,
        ttl: Int,
        incidentCode: Int
    ): ByteArray {
        val buf = ByteBuffer.allocate(16).order(ByteOrder.LITTLE_ENDIAN)
        buf.putInt(victimId.hashCode())
        buf.putInt((lat * 100000.0).toInt())
        buf.putInt((lng * 100000.0).toInt())
        buf.put((heartRate.coerceIn(0, 255)).toByte())
        buf.put((spO2.coerceIn(0, 255)).toByte())
        buf.put((ttl.coerceIn(1, 15)).toByte())
        buf.put((incidentCode.coerceIn(0, 255)).toByte())
        return buf.array()
    }

    @SuppressLint("MissingPermission")
    fun startBroadcast(
        context: Context,
        victimId: String,
        lat: Double,
        lng: Double,
        heartRate: Int,
        spO2: Int,
        ttl: Int,
        incidentCode: Int,
        fullPayloadJson: String
    ): Map<String, Any> {
        if (!hasBlePermissions(context)) {
            return mapOf("started" to false, "reason" to "BLE_PERMISSION_REQUIRED")
        }
        val bm = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter: BluetoothAdapter? = bm?.adapter
        if (adapter == null || !adapter.isEnabled) {
            return mapOf("started" to false, "reason" to "BLUETOOTH_DISABLED")
        }
        val adv = adapter.bluetoothLeAdvertiser
            ?: return mapOf("started" to false, "reason" to "BLE_ADVERTISER_UNSUPPORTED")

        stopBroadcast(context)
        latestPayloadJsonBytes = fullPayloadJson.toByteArray(StandardCharsets.UTF_8)

        return try {
            val serverCallback = object : BluetoothGattServerCallback() {
                override fun onCharacteristicReadRequest(
                    device: BluetoothDevice,
                    requestId: Int,
                    offset: Int,
                    characteristic: BluetoothGattCharacteristic
                ) {
                    if (characteristic.uuid == CHAR_SOS_UUID) {
                        val slice = if (offset >= latestPayloadJsonBytes.size) {
                            ByteArray(0)
                        } else {
                            latestPayloadJsonBytes.copyOfRange(offset, latestPayloadJsonBytes.size)
                        }
                        gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, slice)
                    } else {
                        gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_FAILURE, offset, null)
                    }
                }
            }

            gattServer = bm.openGattServer(context.applicationContext, serverCallback)?.apply {
                val service = BluetoothGattService(SERVICE_UUID, BluetoothGattService.SERVICE_TYPE_PRIMARY)
                val ch = BluetoothGattCharacteristic(
                    CHAR_SOS_UUID,
                    BluetoothGattCharacteristic.PROPERTY_READ,
                    BluetoothGattCharacteristic.PERMISSION_READ
                )
                service.addCharacteristic(ch)
                addService(service)
            }

            val compact16 = encodeCompactBeacon(victimId, lat, lng, heartRate, spO2, ttl, incidentCode)
            val settings = AdvertiseSettings.Builder()
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
                .setConnectable(true)
                .build()

            val data = AdvertiseData.Builder()
                .setIncludeDeviceName(false)
                .addServiceUuid(ParcelUuid(SERVICE_UUID))
                .addServiceData(ParcelUuid(SERVICE_UUID), compact16)
                .build()

            val cb = object : AdvertiseCallback() {
                override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                    isAdvertising = true
                    Log.i(TAG, "BLE Mesh GATT SOS advertising active (16B beacon)")
                }

                override fun onStartFailure(errorCode: Int) {
                    isAdvertising = false
                    Log.w(TAG, "BLE Mesh advertise failed code=$errorCode")
                }
            }
            advertiseCallback = cb
            advertiser = adv
            adv.startAdvertising(settings, data, cb)
            isAdvertising = true
            mapOf("started" to true, "serviceUuid" to SERVICE_UUID.toString(), "beaconBytes" to compact16.size)
        } catch (e: Exception) {
            Log.e(TAG, "BLE Mesh broadcast error: ${e.message}")
            mapOf("started" to false, "reason" to (e.message ?: "BLE_ERROR"))
        }
    }

    @SuppressLint("MissingPermission")
    fun stopBroadcast(context: Context) {
        try {
            advertiseCallback?.let { advertiser?.stopAdvertising(it) }
        } catch (_: Exception) {}
        try {
            gattServer?.close()
        } catch (_: Exception) {}
        advertiseCallback = null
        gattServer = null
        isAdvertising = false
    }
}
