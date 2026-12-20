package com.caeloria.aeternia

import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class AeterniaShareProvider : FileProvider()

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aeternia/share")
            .setMethodCallHandler { call, result ->
                if (call.method != "sharePng") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val name = call.arguments as? String
                if (name == null || !name.matches(Regex("AETERNIA-[0-9]+[.]png"))) {
                    result.error("invalid_image", "Invalid image name", null)
                    return@setMethodCallHandler
                }
                try {
                    val file = File(File(cacheDir, "aeternia-share"), name)
                    require(file.isFile)
                    val uri = FileProvider.getUriForFile(this, "$packageName.aeternia.share", file)
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "image/png"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        clipData = ClipData.newUri(contentResolver, "AETERNIA", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(send, "Chia sẻ ảnh"))
                    result.success(null)
                } catch (error: Exception) {
                    result.error("share_failed", error.message, null)
                }
            }
    }
}
