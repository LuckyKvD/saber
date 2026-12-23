package com.adilhanney.saber

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * ChaCha20-Poly1305 über die Krypto von Android (ab Android 9). Schlüssel und
 * Daten werden nirgends gespeichert oder protokolliert.
 */
object FastCrypto {
    private val worker = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/fastcrypto").setMethodCallHandler { call, result ->
            val mode = when (call.method) {
                "seal" -> Cipher.ENCRYPT_MODE
                "open" -> Cipher.DECRYPT_MODE
                else -> return@setMethodCallHandler result.notImplemented()
            }
            val key = call.argument<ByteArray>("key")
            val nonce = call.argument<ByteArray>("nonce")
            val aad = call.argument<ByteArray>("aad")
            val data = call.argument<ByteArray>("data")
            if (key == null || nonce == null || aad == null || data == null) {
                return@setMethodCallHandler result.error("fastcrypto", "Angaben fehlen", null)
            }
            worker.execute {
                try {
                    val cipher = Cipher.getInstance("ChaCha20/Poly1305/NoPadding")
                    cipher.init(mode, SecretKeySpec(key, "ChaCha20"), IvParameterSpec(nonce))
                    cipher.updateAAD(aad)
                    val out = cipher.doFinal(data)
                    main.post { result.success(out) }
                } catch (e: Throwable) {
                    main.post { result.error("fastcrypto", e.javaClass.simpleName, null) }
                }
            }
        }
    }
}
