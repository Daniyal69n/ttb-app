package com.ttb.opsdesk

import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.IOException
import java.nio.charset.StandardCharsets
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val DAILY_SHEET_CHANNEL = "com.ttb.opsdesk/daily_sheet_files"
        private const val DEVICE_IDENTITY_CHANNEL = "com.ttb.opsdesk/device_identity"
        private const val DEVICE_KEY_ALIAS = "ttb_opsdesk_device_signing_key"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEVICE_IDENTITY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "publicKey" -> result.success(devicePublicKey())
                    "signChallenge" -> {
                        val challenge = call.argument<String>("challenge")
                            ?: throw IllegalArgumentException("The device challenge is missing.")
                        result.success(signDeviceChallenge(challenge))
                    }

                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error(
                    "device_identity_failed",
                    error.message ?: "Secure device identity is unavailable.",
                    null,
                )
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DAILY_SHEET_CHANNEL,
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "savePdfToDownloads" -> {
                        val fileName = call.argument<String>("fileName")
                            ?: throw IllegalArgumentException("A PDF filename is required.")
                        val bytes = call.argument<ByteArray>("bytes")
                            ?: throw IllegalArgumentException("PDF data is missing.")
                        result.success(savePdfToDownloads(fileName, bytes).toString())
                    }

                    "openPdf" -> {
                        val uri = call.argument<String>("uri")
                            ?: throw IllegalArgumentException("A PDF location is required.")
                        openPdf(Uri.parse(uri))
                        result.success(true)
                    }

                    "sharePdf" -> {
                        val uri = call.argument<String>("uri")
                            ?: throw IllegalArgumentException("A PDF location is required.")
                        sharePdf(Uri.parse(uri))
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error(
                    "daily_sheet_file_operation_failed",
                    error.message ?: "The PDF file operation failed.",
                    null,
                )
            }
        }
    }

    private fun loadDeviceKeyEntry(): KeyStore.PrivateKeyEntry {
        check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            "Secure device binding requires Android 6.0 or later."
        }
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getEntry(DEVICE_KEY_ALIAS, null)
        if (existing is KeyStore.PrivateKeyEntry) return existing

        val generator = KeyPairGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_EC,
            "AndroidKeyStore",
        )
        generator.initialize(
            KeyGenParameterSpec.Builder(
                DEVICE_KEY_ALIAS,
                KeyProperties.PURPOSE_SIGN,
            )
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setUserAuthenticationRequired(false)
                .build(),
        )
        generator.generateKeyPair()
        return keyStore.getEntry(DEVICE_KEY_ALIAS, null) as? KeyStore.PrivateKeyEntry
            ?: throw IllegalStateException("Android did not create a secure device key.")
    }

    private fun devicePublicKey(): String {
        val entry = loadDeviceKeyEntry()
        return Base64.encodeToString(entry.certificate.publicKey.encoded, Base64.NO_WRAP)
    }

    private fun signDeviceChallenge(challenge: String): String {
        require(challenge.matches(Regex("^[a-f0-9]{64}$"))) {
            "The device challenge is invalid."
        }
        val signature = Signature.getInstance("SHA256withECDSA")
        signature.initSign(loadDeviceKeyEntry().privateKey)
        signature.update(challenge.toByteArray(StandardCharsets.UTF_8))
        return Base64.encodeToString(signature.sign(), Base64.NO_WRAP)
    }

    private fun savePdfToDownloads(fileName: String, bytes: ByteArray): Uri {
        require(fileName.matches(Regex("^[A-Za-z0-9._-]+\\.pdf$"))) {
            "The PDF filename is invalid."
        }
        require(bytes.isNotEmpty()) { "The PDF file is empty." }
        check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            "Downloads require Android 10 or later on this app version."
        }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/pdf")
            put(
                MediaStore.MediaColumns.RELATIVE_PATH,
                "${Environment.DIRECTORY_DOWNLOADS}/TTB OpsDesk",
            )
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            values,
        ) ?: throw IOException("Android could not create the PDF in Downloads.")

        try {
            contentResolver.openOutputStream(uri, "w")?.use { output ->
                output.write(bytes)
            } ?: throw IOException("Android could not write the PDF file.")

            val publishedValues = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            if (contentResolver.update(uri, publishedValues, null, null) <= 0) {
                throw IOException("Android could not finish saving the PDF.")
            }
            return uri
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }

    private fun openPdf(uri: Uri) {
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/pdf")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "Open PDF"))
    }

    private fun sharePdf(uri: Uri) {
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "application/pdf"
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newUri(contentResolver, "Daily sheet PDF", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "Share PDF"))
    }
}
