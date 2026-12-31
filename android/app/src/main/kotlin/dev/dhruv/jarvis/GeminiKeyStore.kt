package dev.dhruv.jarvis

import android.content.Context
import android.content.pm.ApplicationInfo
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import java.io.File
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Your Gemini key, encrypted with a key that never leaves the Android Keystore. It is left out of
 * backups, never logged, and only given to the app itself, not to the background brief.
 */
class GeminiKeyStore(private val context: Context) {

    private companion object {
        const val PROVIDER = "AndroidKeyStore"
        const val ALIAS = "gemini"
        const val CIPHER = "AES/GCM/NoPadding"
        const val IMPORT_FILE = "gemini-key.txt"
    }

    private val prefs = context.getSharedPreferences("gemini", Context.MODE_PRIVATE)

    val isSaved: Boolean get() = prefs.contains("key")

    /** Throws [GeneralSecurityException] if the phone can't encrypt it. */
    fun save(key: String) {
        val cipher = Cipher.getInstance(CIPHER).apply { init(Cipher.ENCRYPT_MODE, secret()) }
        prefs.edit()
            .putString("key", encode(cipher.doFinal(key.toByteArray())))
            .putString("iv", encode(cipher.iv))
            .apply()
    }

    /** Null if there is none, or if it can't be read any more. Then it's removed as well. */
    fun read(): String? {
        val key = prefs.getString("key", null) ?: return null
        val iv = prefs.getString("iv", null) ?: return null
        return try {
            val cipher = Cipher.getInstance(CIPHER)
            cipher.init(Cipher.DECRYPT_MODE, secret(), GCMParameterSpec(128, decode(iv)))
            String(cipher.doFinal(decode(key)))
        } catch (e: GeneralSecurityException) {
            Log.w(TAG, "The saved Gemini key can't be read any more: ${e.javaClass.simpleName}")
            remove()
            null
        }
    }

    fun remove() = prefs.edit().clear().apply()

    /**
     * For testing: takes the key from a file in the app's private folder, then deletes the file.
     * Does nothing in a release build.
     */
    fun importForTesting() {
        if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0) return
        val file = File(context.filesDir, IMPORT_FILE)
        if (!file.exists()) return
        try {
            file.readText().trim().takeIf { it.isNotEmpty() }?.let(::save)
            Log.i(TAG, "Gemini key imported for testing")
        } catch (e: IOException) {
            Log.w(TAG, "The Gemini key can't be imported: ${e.javaClass.simpleName}")
        } catch (e: GeneralSecurityException) {
            Log.w(TAG, "The Gemini key can't be saved: ${e.javaClass.simpleName}")
        } finally {
            file.delete()
        }
    }

    private fun secret(): SecretKey {
        val store = KeyStore.getInstance(PROVIDER).apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER).run {
            init(
                KeyGenParameterSpec.Builder(
                    ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build()
            )
            generateKey()
        }
    }

    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)

    private fun decode(text: String) = Base64.decode(text, Base64.NO_WRAP)
}
