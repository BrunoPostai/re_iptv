package com.reiptv.re_iptv

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Seals small secrets with an AES key that lives in the Android Keystore.
 *
 * A sealed value is the 12-byte IV followed by the AES-GCM ciphertext and tag.
 */
object SecretKeystore {
    private const val STORE = "AndroidKeyStore"
    private const val ALIAS = "re_iptv_secrets"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128

    fun protect(plain: ByteArray): ByteArray {
        // The Keystore picks the IV itself and refuses one that is handed to it.
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, existingKey() ?: newKey())
        val iv = cipher.iv
        check(iv.size == IV_BYTES) { "Unexpected IV size ${iv.size}" }
        return iv + cipher.doFinal(plain)
    }

    fun unprotect(sealed: ByteArray): ByteArray {
        // A missing key is never replaced here: a new one could not open this.
        val key = checkNotNull(existingKey()) { "No key on this device" }
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, sealed, 0, IV_BYTES))
        return cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES)
    }

    /**
     * Null only when there is no such key. One that is there but cannot be loaded
     * throws, so that a passing Keystore fault does not get the key replaced.
     */
    private fun existingKey(): SecretKey? {
        val store = KeyStore.getInstance(STORE).apply { load(null) }
        if (!store.containsAlias(ALIAS)) return null
        return checkNotNull(store.getKey(ALIAS, null)) { "The key could not be loaded" } as SecretKey
    }

    private fun newKey(): SecretKey =
        KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).run {
            init(
                KeyGenParameterSpec.Builder(
                    ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            generateKey()
        }
}
