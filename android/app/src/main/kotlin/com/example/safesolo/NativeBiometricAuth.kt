package com.example.safesolo

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.util.Log

object NativeBiometricAuth {
    private const val TAG = "NativeBiometricAuth"

    fun canUseBiometric(context: Context): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bm = context.getSystemService(BiometricManager::class.java)
                val status = bm?.canAuthenticate(
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL
                )
                status == BiometricManager.BIOMETRIC_SUCCESS
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val bm = context.getSystemService(BiometricManager::class.java)
                bm?.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS
            } else {
                val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                km?.isDeviceSecure == true
            }
        } catch (e: Exception) {
            Log.w(TAG, "canUseBiometric check failed: ${e.message}")
            false
        }
    }

    fun authenticate(
        activity: Activity,
        title: String,
        subtitle: String,
        callback: (Map<String, Any?>) -> Unit
    ) {
        val mainHandler = Handler(Looper.getMainLooper())
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            mainHandler.post {
                callback(
                    mapOf(
                        "authenticated" to false,
                        "code" to "UNSUPPORTED_OS",
                        "error" to "Thiết bị Android phiên bản quá cũ để xác thực sinh trắc học."
                    )
                )
            }
            return
        }

        if (!canUseBiometric(activity)) {
            mainHandler.post {
                callback(
                    mapOf(
                        "authenticated" to false,
                        "code" to "NOT_ENROLLED",
                        "error" to "Thiết bị chưa bật Vân tay, Khuôn mặt hoặc Khóa màn hình."
                    )
                )
            }
            return
        }

        mainHandler.post {
            try {
                val builder = BiometricPrompt.Builder(activity)
                    .setTitle(title.ifBlank { "Xác thực SafeSolo" })
                    .setSubtitle(subtitle.ifBlank { "Dùng vân tay hoặc khuôn mặt để đăng nhập nhanh" })

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    builder.setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_WEAK or
                            BiometricManager.Authenticators.DEVICE_CREDENTIAL
                    )
                } else {
                    builder.setNegativeButton(
                        "Hủy",
                        activity.mainExecutor
                    ) { _, _ ->
                        callback(
                            mapOf(
                                "authenticated" to false,
                                "code" to "CANCELLED",
                                "error" to "Người dùng đã hủy xác thực."
                            )
                        )
                    }
                }

                val prompt = builder.build()
                val cancellationSignal = CancellationSignal()
                var replied = false

                fun replyOnce(payload: Map<String, Any?>) {
                    if (replied) return
                    replied = true
                    mainHandler.post { callback(payload) }
                }

                prompt.authenticate(
                    cancellationSignal,
                    activity.mainExecutor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) {
                            super.onAuthenticationSucceeded(result)
                            replyOnce(mapOf("authenticated" to true, "code" to "SUCCESS"))
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                            super.onAuthenticationError(errorCode, errString)
                            val cancelled = errorCode == BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED ||
                                errorCode == BiometricPrompt.BIOMETRIC_ERROR_CANCELED ||
                                errorCode == 13
                            replyOnce(
                                mapOf(
                                    "authenticated" to false,
                                    "code" to if (cancelled) "CANCELLED" else "AUTH_ERROR_$errorCode",
                                    "error" to (errString?.toString() ?: "Xác thực sinh trắc học không thành công.")
                                )
                            )
                        }

                        override fun onAuthenticationFailed() {
                            super.onAuthenticationFailed()
                            Log.d(TAG, "Biometric attempt did not match")
                        }
                    }
                )
            } catch (e: Exception) {
                Log.e(TAG, "BiometricPrompt launch error", e)
                callback(
                    mapOf(
                        "authenticated" to false,
                        "code" to "EXCEPTION",
                        "error" to (e.message ?: "Không thể mở hộp thoại sinh trắc học.")
                    )
                )
            }
        }
    }

    fun openGmailApp(activity: Activity): Boolean {
        return try {
            val gmailIntent = activity.packageManager.getLaunchIntentForPackage("com.google.android.gm")
            if (gmailIntent != null) {
                gmailIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                activity.startActivity(gmailIntent)
                return true
            }
            val mailIntent = Intent.makeMainSelectorActivity(
                Intent.ACTION_MAIN,
                Intent.CATEGORY_APP_EMAIL
            )
            mailIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(mailIntent)
            true
        } catch (e: Exception) {
            Log.w(TAG, "openGmailApp failed: ${e.message}")
            false
        }
    }
}
