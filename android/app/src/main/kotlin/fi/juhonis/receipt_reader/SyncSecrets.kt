package fi.juhonis.receipt_reader

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Only ciphertext leaves this boundary; the wrapping key is non-exportable. */
class SyncSecrets {
    private val alias = "receipt_reader.sync.v1"
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "networkPolicy") {
            val factory = javax.net.ssl.TrustManagerFactory.getInstance(javax.net.ssl.TrustManagerFactory.getDefaultAlgorithm())
            factory.init(null as java.security.KeyStore?)
            val roots = factory.trustManagers.filterIsInstance<javax.net.ssl.X509TrustManager>().sumOf { it.acceptedIssuers.size }
            result.success(mapOf("roots" to roots, "cleartext" to android.security.NetworkSecurityPolicy.getInstance().isCleartextTrafficPermitted))
            return
        }
        val bytes = call.arguments as? ByteArray
        if (bytes == null || bytes.size > 262200) {
            result.error("sync_vault", "Protected sync storage unavailable", null); return
        }
        try {
            val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            if (!store.containsAlias(alias)) {
                check(call.method == "protect")
                KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                    init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build())
                }.generateKey()
            }
            val key = store.getKey(alias, null) as SecretKey
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            if (call.method == "protect") {
                cipher.init(Cipher.ENCRYPT_MODE, key)
                result.success(byteArrayOf(1) + cipher.iv + cipher.doFinal(bytes))
            } else if (call.method == "unprotect") {
                check(bytes.size >= 29 && bytes[0] == 1.toByte())
                cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes.copyOfRange(1, 13)))
                result.success(cipher.doFinal(bytes.copyOfRange(13, bytes.size)))
            } else result.notImplemented()
        } catch (_: Exception) { result.error("sync_vault", "Protected sync storage unavailable", null) }
    }
}
