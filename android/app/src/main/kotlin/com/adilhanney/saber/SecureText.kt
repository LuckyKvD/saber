package com.adilhanney.saber

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Verschlüsselt kleine Texte mit einem Schlüssel aus dem Android-Schlüsselspeicher (AES-256-GCM). Der Schlüssel
 * verlässt den Speicher nie und gehört nur dieser App. Der Anrufteil läuft ohne entsperrte Feder, darum nimmt er
 * nicht den Master-Schlüssel der Notizen. Schützt die Dateien vor Auslesen; ein entsperrtes Gerät schützt es nicht.
 */
object SecureText {
    private const val ALIAS = "feder_phone_data_key"
    private const val STORE = "AndroidKeyStore"

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance(STORE).apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE)
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return gen.generateKey()
    }

    /** Klartext → Base64 aus IV (12 Byte) und Geheimtext. */
    fun encrypt(plain: String): String {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        val out = c.iv + c.doFinal(plain.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(out, Base64.NO_WRAP)
    }

    /** Gibt null zurück, wenn der Text kaputt ist oder der Schlüssel fehlt (dann gilt die Liste als leer). */
    fun decrypt(cipherText: String): String? = try {
        val b = Base64.decode(cipherText, Base64.NO_WRAP)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, b, 0, 12))
        String(c.doFinal(b, 12, b.size - 12), Charsets.UTF_8)
    } catch (_: Throwable) {
        null
    }
}
