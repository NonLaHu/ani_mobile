package com.animobile.ani_mobile

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    companion object {
        private const val BG_DOWNLOAD_CHANNEL = "com.animobile.ani_mobile/background_download"
        private const val APP_UPDATER_CHANNEL = "com.animobile.ani_mobile/app_updater"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Channel 1: Native Android Foreground Service for background downloads
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BG_DOWNLOAD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startOrUpdate" -> {
                        val title = call.argument<String>("title") ?: "ani-mobile Downloads"
                        val body = call.argument<String>("body") ?: "Downloading in background..."
                        val progress = call.argument<Int>("progress") ?: -1

                        val intent = Intent(this, DownloadForegroundService::class.java).apply {
                            action = DownloadForegroundService.ACTION_START_OR_UPDATE
                            putExtra(DownloadForegroundService.EXTRA_TITLE, title)
                            putExtra(DownloadForegroundService.EXTRA_BODY, body)
                            putExtra(DownloadForegroundService.EXTRA_PROGRESS, progress)
                        }

                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("FG_START_ERROR", e.message, null)
                        }
                    }

                    "stop" -> {
                        try {
                            val stopIntent = Intent(this, DownloadForegroundService::class.java).apply {
                                action = DownloadForegroundService.ACTION_STOP
                            }
                            startService(stopIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                stopService(Intent(this, DownloadForegroundService::class.java))
                            } catch (_: Exception) {}
                            result.success(true)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // Channel 2: Native App Updater utilities (real version, SHA-256, signature check, uninstall)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val pkgInfo = getInstalledPackageInfo(0)
                            val versionName = pkgInfo?.versionName ?: ""
                            val versionCode = if (pkgInfo != null) getLongVersionCodeCompat(pkgInfo) else 0L
                            result.success(
                                mapOf(
                                    "versionName" to versionName,
                                    "versionCode" to versionCode,
                                ),
                            )
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.message, null)
                        }
                    }

                    "computeSha256" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_ARG", "filePath is required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val hash = sha256File(File(filePath))
                                runOnUiThread { result.success(hash) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("HASH_ERROR", e.message, null) }
                            }
                        }.start()
                    }

                    "checkApkSignatureMatch" -> {
                        val apkPath = call.argument<String>("apkPath")
                        if (apkPath.isNullOrBlank()) {
                            result.error("INVALID_ARG", "apkPath is required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val res = inspectApkSignature(apkPath)
                                runOnUiThread { result.success(res) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("SIG_CHECK_ERROR", e.message, null) }
                            }
                        }.start()
                    }

                    "requestUninstall" -> {
                        try {
                            val intent = Intent(Intent.ACTION_DELETE).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("UNINSTALL_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun getInstalledPackageInfo(flags: Int): PackageInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(flags.toLong()),
            )
        } else {
            packageManager.getPackageInfo(packageName, flags)
        }
    }

    @Suppress("DEPRECATION")
    private fun getArchivePackageInfo(apkPath: String, flags: Int): PackageInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageArchiveInfo(
                apkPath,
                PackageManager.PackageInfoFlags.of(flags.toLong()),
            )
        } else {
            packageManager.getPackageArchiveInfo(apkPath, flags)
        }
    }

    @Suppress("DEPRECATION")
    private fun getLongVersionCodeCompat(info: PackageInfo): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
    }

    @Suppress("DEPRECATION")
    private fun extractSignatureFingerprints(info: PackageInfo?): Set<String> {
        if (info == null) return emptySet()
        val signatures: Array<Signature> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo ?: return emptySet()
            if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners ?: emptyArray()
            } else {
                signingInfo.signingCertificateHistory ?: emptyArray()
            }
        } else {
            info.signatures ?: emptyArray()
        }

        val md = MessageDigest.getInstance("SHA-256")
        return signatures.map { sig ->
            md.reset()
            md.digest(sig.toByteArray()).joinToString("") { "%02x".format(it) }
        }.toSet()
    }

    @Suppress("DEPRECATION")
    private fun inspectApkSignature(apkPath: String): Map<String, Any?> {
        val sigFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }

        val installedInfo = getInstalledPackageInfo(sigFlag)
        val apkInfo = getArchivePackageInfo(apkPath, sigFlag)

        val installedSigs = extractSignatureFingerprints(installedInfo)
        val apkSigs = extractSignatureFingerprints(apkInfo)

        val apkParsed = apkInfo != null
        val matches = apkParsed &&
            installedSigs.isNotEmpty() &&
            apkSigs.isNotEmpty() &&
            installedSigs.intersect(apkSigs).isNotEmpty()

        return mapOf(
            "apkParsed" to apkParsed,
            "matches" to matches,
            "apkVersionName" to (apkInfo?.versionName ?: ""),
            "apkVersionCode" to (if (apkInfo != null) getLongVersionCodeCompat(apkInfo) else 0L),
            "installedVersionName" to (installedInfo?.versionName ?: ""),
            "installedVersionCode" to (if (installedInfo != null) getLongVersionCodeCompat(installedInfo) else 0L),
        )
    }

    private fun sha256File(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        FileInputStream(file).use { fis ->
            var bytesRead = fis.read(buffer)
            while (bytesRead != -1) {
                md.update(buffer, 0, bytesRead)
                bytesRead = fis.read(buffer)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}
