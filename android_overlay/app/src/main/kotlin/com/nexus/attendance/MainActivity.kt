package com.nexus.attendance

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nexus/attendance").setMethodCallHandler { call, result ->
            try {
                val path = call.argument<String>("path") ?: error("Missing photo")
                val file = File(path).canonicalFile
                val root = File(dataDir, "app_flutter/attendance").canonicalFile
                require(file.parentFile == root && file.isFile && file.name.endsWith(".jpg")) { "Invalid photo" }
                when (call.method) {
                    "gallery" -> {
                        require(Build.VERSION.SDK_INT >= 29) { "Android 10 or newer required" }
                        val resolver = contentResolver
                        val old = call.argument<String>("uri")?.let { Uri.parse(it) }
                        val uri = old ?: resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, ContentValues().apply {
                            put(MediaStore.Images.Media.DISPLAY_NAME, "Nexus_${call.argument<String>("id")}.jpg")
                            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Nexus Attendance")
                            put(MediaStore.Images.Media.IS_PENDING, 1)
                        }) ?: error("Cannot create gallery image")
                        try {
                            resolver.openOutputStream(uri, "wt")?.use { out -> file.inputStream().use { it.copyTo(out) } } ?: error("Cannot write gallery")
                            if (old == null) resolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
                        } catch (e: Exception) { if (old == null) resolver.delete(uri, null, null); throw e }
                        result.success(uri.toString())
                    }
                    "share" -> {
                        val uri = Uri.Builder().scheme("content").authority("$packageName.photos").appendPath(file.name).build()
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "image/jpeg"; putExtra(Intent.EXTRA_STREAM, uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            clipData = android.content.ClipData.newUri(contentResolver, "Attendance", uri)
                        }
                        if (call.argument<Boolean>("whatsapp") == true) {
                            val pm = packageManager
                            val pkg = listOf("com.whatsapp", "com.whatsapp.w4b").firstOrNull { intent.setPackage(it); intent.resolveActivity(pm) != null }
                                ?: error("WhatsApp is not installed")
                            intent.setPackage(pkg); startActivity(intent)
                        } else startActivity(Intent.createChooser(intent, "Share attendance"))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("NEXUS", e.message, null) }
        }
    }
}
