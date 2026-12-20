package com.flowtrace.flowtrace

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/** Only the private, verified APK may be offered to Android's installer. */
@Suppress("DEPRECATION")
class UpdateBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "com.flowtrace/updates")
    private val worker = Executors.newSingleThreadExecutor()
    private val cache = File(activity.cacheDir, "flowtrace-updates")
    private val apk = File(cache, "package.apk")
    private val manager get() = activity.packageManager
    private val flags = if (Build.VERSION.SDK_INT >= 28)
        PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
    private val installed get() = manager.getPackageInfo(activity.packageName, flags)
    private var pending: MethodChannel.Result? = null
    private var resumeInstall: (() -> Unit)? = null

    private fun code(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    private fun signers(info: PackageInfo) =
        if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners?.toSet()
        else info.signatures?.toSet()

    private fun allowed() = Build.VERSION.SDK_INT < 26 || manager.canRequestPackageInstalls()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "runtime" -> {
                    val info = installed
                    result.success(mapOf(
                        "version" to "${info.versionName}+${code(info)}",
                        "cache" to cache.absolutePath,
                    ))
                }
                "install" -> {
                    if (pending != null) {
                        result.error("busy", null, null)
                        return@setMethodCallHandler
                    }
                    pending = result
                    val name = call.argument<String>("name")
                    val build = call.argument<Int>("build")
                    val sha = call.argument<String>("sha256")
                    resumeInstall = { verifyAndInstall(name, build, sha) }
                    try {
                        if (allowed()) resumeInstall?.invoke()
                        else activity.startActivityForResult(
                            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${activity.packageName}")), REQUEST_ACCESS
                        )
                    } catch (_: Exception) {
                        finish("permission")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun verifyAndInstall(name: String?, build: Int?, sha: String?) {
        worker.execute {
            val valid = runCatching {
                val digest = MessageDigest.getInstance("SHA-256")
                apk.inputStream().buffered().use { stream ->
                    val chunk = ByteArray(65536)
                    while (true) {
                        val read = stream.read(chunk)
                        if (read < 0) break
                        digest.update(chunk, 0, read)
                    }
                }
                val actual = digest.digest().joinToString("") { "%02x".format(it) }
                if (actual != sha) return@runCatching false
                val next = manager.getPackageArchiveInfo(apk.absolutePath, flags)
                    ?: return@runCatching false
                val current = installed
                next.packageName == current.packageName && next.versionName == name &&
                    code(next) == build?.toLong() && code(next) > code(current) &&
                    !signers(current).isNullOrEmpty() && signers(next) == signers(current)
            }.getOrDefault(false)
            activity.runOnUiThread {
                if (pending == null) return@runOnUiThread
                if (!valid) {
                    finish("invalid")
                    return@runOnUiThread
                }
                try {
                    val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", apk)
                    val intent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                        data = uri
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        putExtra(Intent.EXTRA_RETURN_RESULT, true)
                    }
                    activity.startActivityForResult(intent, REQUEST_INSTALL)
                } catch (_: Exception) {
                    finish("installer")
                }
            }
        }
    }

    fun onResult(request: Int, result: Int): Boolean {
        when (request) {
            REQUEST_ACCESS -> if (allowed()) resumeInstall?.invoke() else finish("permission")
            REQUEST_INSTALL -> finish(if (result == Activity.RESULT_OK) null else "cancelled")
            else -> return false
        }
        return true
    }

    private fun finish(error: String?) {
        val result = pending
        pending = null
        resumeInstall = null
        if (error == null) result?.success(null) else result?.error(error, null, null)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        finish("cancelled")
        worker.shutdownNow()
    }

    private companion object {
        const val REQUEST_ACCESS = 6911
        const val REQUEST_INSTALL = 6912
    }
}
