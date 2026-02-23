package it.os3.paranoid

import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity: FlutterFragmentActivity() {
    private val CHANNEL = "it.os3.paranoid/signing_info"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getSigningCertSha1" -> {
                    try {
                        val sha1 = getSigningCertSha1()
                        result.success(sha1)
                    } catch (e: Exception) {
                        result.error("SIGNING_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun getSigningCertSha1(): String {
        val packageName = applicationContext.packageName
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            info.signingInfo?.apkContentsSigners ?: emptyArray()
        } else {
            val info = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
            info.signatures ?: emptyArray()
        }

        if (signatures.isEmpty()) return "No signatures found"

        val md = MessageDigest.getInstance("SHA-1")
        val digest = md.digest(signatures[0].toByteArray())
        return digest.joinToString(":") { "%02X".format(it) }
    }
}
