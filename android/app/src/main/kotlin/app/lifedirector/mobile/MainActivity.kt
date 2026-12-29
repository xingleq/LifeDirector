package app.lifedirector.mobile

import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import androidx.exifinterface.media.ExifInterface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "app.lifedirector.mobile/storage",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "noBackupDirectory" -> result.success(noBackupFilesDir.absolutePath)
                    "inspect" -> {
                        val path = call.argument<String>("path")!!
                        try {
                            if (call.argument<Boolean>("audio") == true) {
                                val reader = MediaMetadataRetriever()
                                try {
                                    reader.setDataSource(path)
                                    val duration = reader.extractMetadata(
                                        MediaMetadataRetriever.METADATA_KEY_DURATION
                                    )?.toLongOrNull() ?: 0L
                                    require(duration > 0)
                                    result.success(mapOf("duration" to duration))
                                } finally {
                                    reader.release()
                                }
                            } else {
                                val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                BitmapFactory.decodeFile(path, options)
                                require(options.outWidth > 0 && options.outHeight > 0)
                                val exif = runCatching { ExifInterface(path) }.getOrNull()
                                result.success(mapOf(
                                    "date" to exif?.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL),
                                    "offset" to exif?.getAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL)
                                ))
                            }
                        } catch (_: Exception) {
                            result.error("unreadable", "无法读取素材", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
