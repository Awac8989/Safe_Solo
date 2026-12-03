package com.example.safesolo

import android.accounts.AccountManager
import android.app.Activity
import android.content.Intent
import android.util.Log
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

object NativeGoogleSignIn {
    private const val TAG = "NativeGoogleSignIn"
    const val REQ_CODE_PICK_GOOGLE_ACCOUNT = 1009

    fun signInWithCredentialManager(
        activity: Activity,
        webClientId: String,
        callback: (Map<String, Any?>) -> Unit,
    ) {
        val cleanClientId = webClientId.trim()
        if (cleanClientId.isEmpty() || !cleanClientId.contains(".apps.googleusercontent.com")) {
            callback(
                mapOf(
                    "success" to false,
                    "code" to "MISSING_WEB_CLIENT_ID",
                    "error" to "Chưa cấu hình Google Web Client ID.",
                )
            )
            return
        }

        val credentialManager = CredentialManager.create(activity)
        val googleOption = GetSignInWithGoogleOption.Builder(cleanClientId)
            .build()
        val request = GetCredentialRequest.Builder()
            .addCredentialOption(googleOption)
            .build()

        CoroutineScope(Dispatchers.Main).launch {
            try {
                val result = credentialManager.getCredential(
                    context = activity,
                    request = request,
                )
                val credential = result.credential
                if (credential is CustomCredential &&
                    credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
                ) {
                    val googleCred = GoogleIdTokenCredential.createFrom(credential.data)
                    callback(
                        mapOf(
                            "success" to true,
                            "idToken" to googleCred.idToken,
                            "email" to googleCred.id,
                            "displayName" to (googleCred.displayName ?: ""),
                            "photoUrl" to (googleCred.profilePictureUri?.toString() ?: ""),
                        )
                    )
                } else {
                    callback(
                        mapOf(
                            "success" to false,
                            "code" to "UNEXPECTED_CREDENTIAL",
                            "error" to "Không nhận được Google ID Token hợp lệ.",
                        )
                    )
                }
            } catch (_: GetCredentialCancellationException) {
                callback(
                    mapOf(
                        "success" to false,
                        "code" to "CANCELLED",
                        "error" to "Bạn đã hủy chọn tài khoản Google.",
                    )
                )
            } catch (e: GetCredentialException) {
                Log.w(TAG, "CredentialManager error: ${e.type} - ${e.message}")
                callback(
                    mapOf(
                        "success" to false,
                        "code" to "CREDENTIAL_ERROR",
                        "error" to (e.message ?: "Không thể mở hộp thoại Google Sign-In."),
                    )
                )
            } catch (e: Exception) {
                Log.e(TAG, "Unexpected Google Sign-In error", e)
                callback(
                    mapOf(
                        "success" to false,
                        "code" to "EXCEPTION",
                        "error" to (e.message ?: "Lỗi đăng nhập Google."),
                    )
                )
            }
        }
    }

    fun launchGoogleAccountPicker(activity: Activity): Boolean {
        return try {
            val intent: Intent = AccountManager.newChooseAccountIntent(
                null,
                null,
                arrayOf("com.google"),
                null,
                null,
                null,
                null,
            )
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_CODE_PICK_GOOGLE_ACCOUNT)
            true
        } catch (e: Exception) {
            Log.e(TAG, "launchGoogleAccountPicker failed", e)
            false
        }
    }
}

