package app.lifedirector.mobile

import android.graphics.BitmapFactory
import android.graphics.Bitmap
import android.os.Build
import android.media.ThumbnailUtils
import android.provider.MediaStore
import java.io.ByteArrayOutputStream
import android.content.Intent
import android.net.Uri
import vault.Vault
import android.media.MediaMetadataRetriever
import androidx.exifinterface.media.ExifInterface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var picker: MethodChannel.Result? = null
    private val privacy by lazy { JournalPrivacy(this) }

    override fun onCreate(state: android.os.Bundle?) {
        privacy.updateWindow()
        super.onCreate(state)
    }

    override fun onDestroy() {
        privacy.close()
        super.onDestroy()
    }

    @Deprecated("Activity result bridge for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (privacy.handleResult(requestCode, resultCode)) return
        if (requestCode == 4821) {
            val pending = picker
            picker = null
            val uri = data?.data
            if (resultCode != RESULT_OK) pending?.success(null)
            else if (uri?.scheme == "content") pending?.success(uri.toString())
            else pending?.error("document", "无法打开文件", null)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun descriptor(uri: Uri, mode: String): Long =
        requireNotNull(contentResolver.openFileDescriptor(uri, mode)).use {
            it.detachFd().toLong()
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "app.lifedirector.journal/waveform",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                if (call.method != "peaks") result.notImplemented()
                else result.success(runCatching { waveform(call.arguments as String) }.getOrNull())
            }
        MethodChannel(messenger, "app.lifedirector.journal/settings")
            .setMethodCallHandler(privacy::handle)
        MethodChannel(messenger, "app.lifedirector.mobile/backup")
            .setMethodCallHandler { call, result ->
                if (call.method != "choose") return@setMethodCallHandler result.notImplemented()
                if (picker != null) return@setMethodCallHandler result.error("busy", null, null)
                val name = call.argument<String>("name")
                val intent = Intent(if (name == null) Intent.ACTION_OPEN_DOCUMENT else Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = if (name == null) "*/*" else "application/octet-stream"
                    putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                    if (name != null) putExtra(Intent.EXTRA_TITLE, name)
                }
                picker = result
                try {
                    startActivityForResult(intent, 4821)
                } catch (_: Exception) {
                    picker = null
                    result.error("document", "没有可用的文件选择器", null)
                }
            }
        MethodChannel(messenger, "app.lifedirector.mobile/storage",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "noBackupDirectory" -> result.success(noBackupFilesDir.absolutePath)
                    "availableBytes" -> result.success(noBackupFilesDir.usableSpace)
                    "videoCover" -> {
                        try {
                            val path = call.argument<String>("path")!!
                            val bitmap = if (Build.VERSION.SDK_INT >= 27) {
                                val reader = MediaMetadataRetriever()
                                try {
                                    reader.setDataSource(path)
                                    reader.getScaledFrameAtTime(-1L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 768, 768)
                                } finally {
                                    reader.release()
                                }
                            } else {
                                @Suppress("DEPRECATION")
                                ThumbnailUtils.createVideoThumbnail(path, MediaStore.Video.Thumbnails.MINI_KIND)
                            }
                            result.success(bitmap?.let {
                                try {
                                    val output = ByteArrayOutputStream()
                                    if (it.compress(Bitmap.CompressFormat.JPEG, 83, output)) output.toByteArray() else null
                                } finally {
                                    it.recycle()
                                }
                            })
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }
                    "write", "verify", "read" -> {
                        try {
                            val uri = Uri.parse(call.argument<String>("uri")!!)
                            val folder = call.argument<String>("folder")!!
                            val password = call.argument<String>("password")!!
                            Vault.touch()
                            if (call.method == "write") {
                                val root = call.argument<String>("root")!!
                                Vault.write(descriptor(uri, "wt"), folder, root, password)
                            } else {
                                val limit = noBackupFilesDir.usableSpace - 32L * 1024 * 1024
                                Vault.read(descriptor(uri, "r"), folder, password, call.method == "verify", limit)
                            }
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("backup", "备份文件处理失败", null)
                        } catch (_: LinkageError) {
                            result.error("native", "设备无法加载备份组件", null)
                        }
                    }
                    "inspect" -> {
                        val path = call.argument<String>("path")!!
                        try {
                            if (call.argument<Boolean>("timed") == true) {
                                val reader = MediaMetadataRetriever()
                                try {
                                    reader.setDataSource(path)
                                    val track = if (call.argument<Boolean>("video") == true)
                                        MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO
                                    else MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO
                                    require(reader.extractMetadata(track) == "yes")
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
