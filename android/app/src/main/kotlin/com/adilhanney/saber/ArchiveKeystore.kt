package com.adilhanney.saber

import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.provider.DocumentsContract
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Feder-Archiv: ein Schlüssel im Android-Schlüsselspeicher, der nur unmittelbar
 * nach einem starken Fingerabdruck benutzt werden kann. Keine Geräte-PIN als
 * Ersatz. Ein neu angelernter Finger macht den Schlüssel ungültig.
 */
class ArchiveKeystore(private val activity: FragmentActivity) {
    private val alias = "feder_archive_v1"
    private val strong = BiometricManager.Authenticators.BIOMETRIC_STRONG

    fun status(): String = when (BiometricManager.from(activity).canAuthenticate(strong)) {
        BiometricManager.BIOMETRIC_SUCCESS -> "ok"
        BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED -> "none"
        else -> "unavailable"
    }

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun generate(strongBox: Boolean): SecretKey {
        val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= 30) {
            spec.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        }
        if (strongBox && Build.VERSION.SDK_INT >= 28) spec.setIsStrongBoxBacked(true)
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(spec.build())
        return g.generateKey()
    }

    private fun newKey(): SecretKey = try {
        generate(true)
    } catch (e: Exception) {
        generate(false)
    }

    private fun encryptCipher(): Cipher {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val old = store().getKey(alias, null) as SecretKey?
        if (old != null) {
            try {
                cipher.init(Cipher.ENCRYPT_MODE, old)
                return cipher
            } catch (e: KeyPermanentlyInvalidatedException) {
                store().deleteEntry(alias)
            }
        }
        cipher.init(Cipher.ENCRYPT_MODE, newKey())
        return cipher
    }

    /** [seal]: Klartext verschließen (Ergebnis: IV + Geheimtext), sonst öffnen. */
    fun run(seal: Boolean, data: ByteArray, result: MethodChannel.Result) {
        val cipher: Cipher
        try {
            if (seal) {
                cipher = encryptCipher()
            } else {
                val key = store().getKey(alias, null) as SecretKey?
                if (key == null || data.size < 13) {
                    result.error("invalidated", "Der Geräteschlüssel fehlt.", null)
                    return
                }
                cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, data, 0, 12))
            }
        } catch (e: KeyPermanentlyInvalidatedException) {
            result.error("invalidated", "Der Geräteschlüssel gilt nicht mehr.", null)
            return
        } catch (e: Exception) {
            result.error("keystore", "Schlüsselspeicher: " + e.javaClass.simpleName, null)
            return
        }
        val prompt = BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(auth: BiometricPrompt.AuthenticationResult) {
                try {
                    val c = auth.cryptoObject!!.cipher!!
                    result.success(if (seal) c.iv + c.doFinal(data) else c.doFinal(data, 12, data.size - 12))
                } catch (e: Exception) {
                    result.error("keystore", "Schlüsselspeicher: " + e.javaClass.simpleName, null)
                }
            }

            override fun onAuthenticationError(code: Int, message: CharSequence) {
                result.error("cancelled", message.toString(), null)
            }
        })
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Feder-Archiv")
            .setSubtitle(if (seal) "Fingerabdruck zum Verschließen des Archivs" else "Fingerabdruck, danach die Archiv-PIN")
            .setNegativeButtonText("Abbrechen")
            .setAllowedAuthenticators(strong)
            .build()
        prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    companion object {
        /** Freier Platz des Datenträgers, auf dem der gewählte Ordner liegt; -1 = unbekannt. */
        fun freeSpace(tree: Uri): Long = try {
            if (tree.authority != "com.android.externalstorage.documents") {
                -1L
            } else {
                val volume = DocumentsContract.getTreeDocumentId(tree).substringBefore(':')
                @Suppress("DEPRECATION")
                val path = if (volume == "primary") Environment.getExternalStorageDirectory().path else "/storage/$volume"
                StatFs(path).availableBytes
            }
        } catch (e: Exception) {
            -1L
        }
    }
}
