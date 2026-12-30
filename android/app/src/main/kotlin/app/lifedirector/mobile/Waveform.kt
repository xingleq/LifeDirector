package app.lifedirector.mobile

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import java.nio.ByteOrder
import kotlin.math.abs

// Decode one local recording at a time, retaining only a small peak envelope.
// A timeout or unsupported codec leaves the normal seek bar available.
internal fun waveform(path: String): List<Int> {
    val extractor = MediaExtractor()
    try {
        extractor.setDataSource(path)
        val track = (0 until extractor.trackCount).first {
            extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
        }
        extractor.selectTrack(track)
        val format = extractor.getTrackFormat(track)
        val duration = format.getLong(MediaFormat.KEY_DURATION).coerceAtLeast(1L)
        val decoder = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        try {
            decoder.configure(format, null, null, 0)
            decoder.start()
            val peaks = IntArray(84)
            val info = MediaCodec.BufferInfo()
            val deadline = SystemClock.elapsedRealtime() + 6000L
            var eos = false
            while (SystemClock.elapsedRealtime() < deadline) {
                val input = if (eos) -1 else decoder.dequeueInputBuffer(2000)
                if (input >= 0) {
                    val size = extractor.readSampleData(decoder.getInputBuffer(input)!!, 0)
                    eos = size < 0
                    decoder.queueInputBuffer(input, 0, size.coerceAtLeast(0),
                        extractor.sampleTime.coerceAtLeast(0L), if (eos) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                    if (!eos) extractor.advance()
                }
                val output = decoder.dequeueOutputBuffer(info, 2000)
                if (output < 0) continue
                if (info.size > 0) {
                    val shorts = decoder.getOutputBuffer(output)!!.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                    val bucket = (info.presentationTimeUs * peaks.size / duration).toInt().coerceIn(peaks.indices)
                    var peak = peaks[bucket]
                    while (shorts.hasRemaining()) peak = maxOf(peak, abs(shorts.get().toInt()))
                    peaks[bucket] = peak
                }
                decoder.releaseOutputBuffer(output, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return peaks.toList()
            }
            return emptyList()
        } finally { decoder.release() }
    } finally { extractor.release() }
}
