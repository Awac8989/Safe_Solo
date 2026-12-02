package com.example.safesolo

import android.app.Activity
import android.content.Context
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.IsoDep
import android.nfc.tech.Ndef
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.nio.charset.StandardCharsets

/**
 * Real Android NfcAdapter Reader (IsoDep APDU + NDEF + UID) for Vietnamese e-CCCD
 * chip detection & physical SafeTag NFC scanning without hardcoded simulation.
 */
object NfcHardwareReader {
    private const val TAG = "NfcHardwareReader"
    private val EMTRD_AID_APDU = byteArrayOf(
        0x00, 0xA4.toByte(), 0x04, 0x0C, 0x07,
        0xA0.toByte(), 0x00, 0x00, 0x02, 0x47, 0x10, 0x01
    )
    private var timeoutRunnable: Runnable? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    fun getStatus(context: Context): Map<String, Any> {
        val adapter = NfcAdapter.getDefaultAdapter(context)
        return mapOf(
            "supported" to (adapter != null),
            "enabled" to (adapter?.isEnabled == true)
        )
    }

    fun startReader(activity: Activity, timeoutMs: Long = 20000L): Map<String, Any> {
        val adapter = NfcAdapter.getDefaultAdapter(activity)
            ?: return mapOf("started" to false, "reason" to "NFC_UNSUPPORTED")
        if (!adapter.isEnabled) {
            return mapOf("started" to false, "reason" to "NFC_DISABLED")
        }

        stopReader(activity)

        val flags = NfcAdapter.FLAG_READER_NFC_A or
            NfcAdapter.FLAG_READER_NFC_B or
            NfcAdapter.FLAG_READER_NFC_F or
            NfcAdapter.FLAG_READER_NFC_V

        val options = Bundle().apply {
            putInt(NfcAdapter.EXTRA_READER_PRESENCE_CHECK_DELAY, 250)
        }

        adapter.enableReaderMode(
            activity,
            { tag: Tag -> handleTag(activity, tag) },
            flags,
            options
        )

        timeoutRunnable = Runnable {
            stopReader(activity)
            WatchNativeBridgeBus.emitToFlutter(
                mapOf(
                    "sensorType" to "NFC_TAG_TIMEOUT",
                    "timestamp" to System.currentTimeMillis()
                )
            )
        }
        mainHandler.postDelayed(timeoutRunnable!!, timeoutMs)
        Log.i(TAG, "Hardware NFC ReaderMode enabled")
        return mapOf("started" to true, "timeoutMs" to timeoutMs)
    }

    fun stopReader(activity: Activity) {
        timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        timeoutRunnable = null
        try {
            NfcAdapter.getDefaultAdapter(activity)?.disableReaderMode(activity)
        } catch (_: Exception) {}
    }

    private fun handleTag(activity: Activity, tag: Tag) {
        val uidHex = tag.id.joinToString("") { "%02X".format(it) }
        val techList = tag.techList.map { it.substringAfterLast('.') }
        var ndefText: String? = null
        var isEmrtdCccd = false
        var statusWord = ""

        try {
            val ndef = Ndef.get(tag)
            if (ndef != null) {
                ndef.connect()
                val msg = ndef.ndefMessage
                ndefText = msg?.records?.joinToString(" | ") { rec ->
                    String(rec.payload, StandardCharsets.UTF_8).replace(Regex("[^\\x20-\\x7E\\u00C0-\\u1EF9:/?=&_-]"), "")
                }
                ndef.close()
            }
        } catch (_: Exception) {}

        try {
            val iso = IsoDep.get(tag)
            if (iso != null) {
                iso.connect()
                iso.timeout = 2500
                val resp = iso.transceive(EMTRD_AID_APDU)
                if (resp.size >= 2) {
                    val sw1 = resp[resp.size - 2].toInt() and 0xFF
                    val sw2 = resp[resp.size - 1].toInt() and 0xFF
                    statusWord = "%02X%02X".format(sw1, sw2)
                    // 9000 (selected) or 6982 / 6985 (BAC security required) confirms real ICAO 9303 / e-CCCD chip
                    isEmrtdCccd = statusWord == "9000" || statusWord == "6982" || statusWord == "6985"
                }
                iso.close()
            }
        } catch (e: Exception) {
            Log.d(TAG, "IsoDep probe note: ${e.message}")
        }

        mainHandler.post { stopReader(activity) }

        WatchNativeBridgeBus.emitToFlutter(
            mapOf(
                "sensorType" to "NFC_TAG_READ",
                "uidHex" to uidHex,
                "techList" to techList,
                "isEmrtdChip" to isEmrtdCccd,
                "apduStatus" to statusWord,
                "ndefText" to (ndefText ?: ""),
                "timestamp" to System.currentTimeMillis()
            )
        )
    }
}
