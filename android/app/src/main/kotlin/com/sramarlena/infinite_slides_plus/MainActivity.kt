package com.sramarlena.infinite_slides_plus

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.net.Uri
import android.content.Intent
import android.app.Activity
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.WindowManager
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.infiniteslides.fileio"
    private val REQ_PICK = 1001
    private var pending: MethodChannel.Result? = null
    private var pendingTargetDir: String? = null
    private var pendingPrefix: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readBytesFromUri" -> {
                        val uri = call.argument<String>("uri")
                        if (uri == null) {
                            result.error("NO_URI", "uri is null", null)
                            return@setMethodCallHandler
                        }
                        val bytes = readBytes(uri)
                        if (bytes != null) result.success(bytes)
                        else result.error("READ_FAIL", "cannot read $uri", null)
                    }
                    "getSharedFromIntent" -> result.success(sharedUris(intent))
                    "setBrightness" -> {
                        // 调节当前窗口亮度：0.01~1.0，值越大越亮（1.0=100%，不再是"跟随系统"）
                        // 退出时用 restoreBrightness 恢复系统默认
                        try {
                            val value = call.argument<Double>("value") ?: 1.0
                            val syncSystem = call.argument<Boolean>("syncSystem") ?: false
                            val lp = window.attributes
                            lp.screenBrightness = value.coerceIn(0.01, 1.0).toFloat()
                            window.attributes = lp
                            if (syncSystem) writeSystemBrightness(value)
                            result.success(true)
                        } catch (e: Exception) {
                            try { result.error("BRIGHT_FAIL", e.message, null) } catch (_: Exception) { }
                        }
                    }
                    "getSystemBrightness" -> {
                        // 读取系统当前亮度，归一化到 0.01~1.0
                        try {
                            val v = readSystemBrightness()
                            result.success(v.toDouble())
                        } catch (e: Exception) {
                            result.success(1.0)
                        }
                    }
                    "restoreBrightness" -> {
                        // 恢复为跟随系统亮度
                        try {
                            val lp = window.attributes
                            lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            window.attributes = lp
                            result.success(true)
                        } catch (e: Exception) {
                            try { result.success(true) } catch (_: Exception) { }
                        }
                    }
                    "canWriteSettings" -> {
                        result.success(Settings.System.canWrite(this))
                    }
                    "openWriteSettings" -> {
                        try {
                            val i = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS)
                            i.data = Uri.parse("package:$packageName")
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success(true)
                        } catch (e: Exception) {
                            try { result.error("OPEN_SETTINGS_FAIL", e.message, null) } catch (_: Exception) { }
                        }
                    }
                    "setSystemBrightness" -> {
                        // 直接写系统亮度（需 WRITE_SETTINGS 权限）
                        try {
                            val value = call.argument<Double>("value") ?: 1.0
                            val ok = writeSystemBrightness(value)
                            result.success(ok)
                        } catch (e: Exception) {
                            try { result.success(false) } catch (_: Exception) { }
                        }
                    }
                    "keepScreenOn" -> {
                        // 播放期间保持屏幕常亮
                        try {
                            val on = call.argument<Boolean>("on") ?: false
                            if (on) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            result.success(true)
                        } catch (e: Exception) {
                            try { result.error("KEEP_FAIL", e.message, null) } catch (_: Exception) { }
                        }
                    }
                    "pickImagesToDir" -> {
                        // 流式导入：Kotlin 把图片直接写入 app 私有目录，只返回文件名列表，
                        // 避免把多张大图的字节整批塞进 MethodChannel 造成 OOM 闪退
                        try {
                            if (pending != null) {
                                result.success(emptyList<String>())
                                return@setMethodCallHandler
                            }
                            pending = result
                            pendingTargetDir = call.argument<String>("targetDir")
                            pendingPrefix = call.argument<String>("prefix")
                                ?: System.currentTimeMillis().toString()
                            val pick = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                type = "image/*"
                                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                                addCategory(Intent.CATEGORY_OPENABLE)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                            }
                            startActivityForResult(pick, REQ_PICK)
                        } catch (e: Exception) {
                            pending = null
                            try { result.error("PICK_FAIL", e.message, null) } catch (_: Exception) { }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK) return
        val r = pending ?: return
        pending = null
        val targetDir = pendingTargetDir
        val prefix = pendingPrefix ?: "img"
        pendingTargetDir = null
        pendingPrefix = null
        try {
            if (resultCode != Activity.RESULT_OK || data == null || targetDir.isNullOrEmpty()) {
                r.success(emptyList<String>())
                return
            }
            val uris = mutableListOf<Uri>()
            data.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
            } ?: data.data?.let { uris.add(it) }

            val dir = File(targetDir)
            if (!dir.exists()) dir.mkdirs()
            val names = mutableListOf<String>()
            var index = 0
            for (u in uris) {
                try {
                    val ext = resolveExt(u)
                    val fileName = "${prefix}_${index}$ext"
                    val target = File(dir, fileName)
                    contentResolver.openInputStream(u)?.use { input: InputStream ->
                        FileOutputStream(target).use { out ->
                            val buf = ByteArray(64 * 1024)
                            var n = input.read(buf)
                            while (n > 0) {
                                out.write(buf, 0, n)
                                n = input.read(buf)
                            }
                        }
                    }
                    if (target.exists() && target.length() > 0) {
                        names.add(fileName)
                        index++
                    }
                } catch (_: Exception) { }
            }
            r.success(names)
        } catch (e: Exception) {
            try { r.success(emptyList<String>()) } catch (_: Exception) { }
        }
    }

    /** 从 content uri 推断扩展名（优先显示名，其次 MIME） */
    private fun resolveExt(uri: Uri): String {
        var ext: String? = null
        try {
            val proj = arrayOf(OpenableColumns.DISPLAY_NAME)
            contentResolver.query(uri, proj, null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = c.getString(idx) ?: ""
                        val dot = name.lastIndexOf('.')
                        if (dot > 0 && dot < name.length - 1) {
                            ext = name.substring(dot).lowercase()
                        }
                    }
                }
            }
        } catch (_: Exception) { }
        if (ext != null) return ext!!
        val mime = try { contentResolver.getType(uri) } catch (_: Exception) { null }
        return when {
            mime == null -> ".jpg"
            mime.contains("png") -> ".png"
            mime.contains("webp") -> ".webp"
            mime.contains("gif") -> ".gif"
            mime.contains("heic") -> ".heic"
            mime.contains("bmp") -> ".bmp"
            else -> ".jpg"
        }
    }

    /** 读取系统亮度，返回 0.01~1.0 */
    private fun readSystemBrightness(): Float {
        return try {
            val v = Settings.System.getInt(
                contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128)
            // 系统亮度范围常见为 0~255
            (v.toFloat() / 255f).coerceIn(0.01f, 1f)
        } catch (e: Exception) {
            1f
        }
    }

    /** 写入系统亮度 value(0.01~1.0)，返回是否成功（无权限返回 false） */
    private fun writeSystemBrightness(value: Double): Boolean {
        return try {
            if (!Settings.System.canWrite(this)) return false
            val v = (value.coerceIn(0.01, 1.0) * 255).toInt().coerceIn(1, 255)
            Settings.System.putInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, v)
            // 关闭自动亮度，否则系统亮度写入会被自动亮度覆盖
            try {
                Settings.System.putInt(
                    contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE,
                    Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL)
            } catch (_: Exception) { }
            true
        } catch (e: Exception) {
            false
        }
    }

    /** 读取 content:// 或 file:// 的字节（分享/单张场景用） */
    private fun readBytes(uriStr: String): ByteArray? {
        return try {
            val uri = Uri.parse(uriStr)
            val input: InputStream? = if (uri.scheme == "content" || uri.scheme == "file") {
                contentResolver.openInputStream(uri)
            } else {
                File(uriStr).inputStream()
            }
            input?.use { stream ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(64 * 1024)
                var n = stream.read(buf)
                while (n > 0) {
                    out.write(buf, 0, n)
                    n = stream.read(buf)
                }
                out.toByteArray()
            }
        } catch (e: Exception) {
            null
        }
    }

    private fun sharedUris(intent: Intent?): List<String> {
        if (intent == null) return emptyList()
        val list = mutableListOf<String>()
        try {
            when (intent.action) {
                Intent.ACTION_SEND -> {
                    @Suppress("DEPRECATION")
                    val uri: Uri? = intent.getParcelableExtra(Intent.EXTRA_STREAM)
                    uri?.let { list.add(it.toString()) }
                }
                Intent.ACTION_SEND_MULTIPLE -> {
                    @Suppress("DEPRECATION")
                    val uris: ArrayList<Uri>? = intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
                    uris?.forEach { list.add(it.toString()) }
                }
                Intent.ACTION_VIEW -> intent.data?.let { list.add(it.toString()) }
            }
        } catch (_: Exception) { }
        return list
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }
}
