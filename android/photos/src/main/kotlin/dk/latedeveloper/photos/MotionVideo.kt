package dk.latedeveloper.photos

import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.Renderer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import kotlin.math.roundToInt

/** Develops the short video of a Motion Photo with the same recipe as the photo. The sound follows along untouched. */
internal object MotionVideo {
    private const val AVC = MediaFormat.MIMETYPE_VIDEO_AVC
    /** Developed side by side. More would take too much memory. */
    private const val AT_ONCE = 4
    /** Microseconds to wait for the encoder at a time. */
    private const val WAIT = 10_000L
    /** Nanoseconds without an answer before giving up, so one video can't stop the darkroom. */
    private const val PATIENCE = 60_000_000_000L

    suspend fun develop(original: File, recipe: Recipe, copy: File) = withContext(Dispatchers.Default) {
        try {
            MediaMetadataRetriever().use { frames ->
                frames.setDataSource(original.path)
                val source = Source.of(original)
                val count = minOf(frames.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT)?.toIntOrNull() ?: 0, source.times.size)
                if (count == 0) throw IOException("The video has no pictures")
                var encoder: Encoder? = null
                try {
                    for (first in 0 until count step AT_ONCE) {
                        val some = frames.getFramesAtIndex(first, minOf(AT_ONCE, count - first))
                        val developed = coroutineScope {
                            some.map { frame -> async { Renderer(frame.toPicture().also { frame.recycle() }, recipe).picture() } }.awaitAll()
                        }
                        val target = encoder ?: Encoder(developed[0], source, original, copy).also { encoder = it }
                        developed.forEachIndexed { i, picture ->
                            ensureActive()
                            target.add(picture, source.times[first + i])
                        }
                    }
                    encoder!!.finish()
                } finally {
                    encoder?.close()
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: RuntimeException) {
            // What the system's video tools throw when they give up.
            throw IOException("The video can't be developed", e)
        }
    }

    /** What the frames don't tell themselves. The first video in the file counts. Some phones add another in high resolution. */
    private class Source(/** Microseconds, in the order they are shown. */ val times: List<Long>, val bitsPerSecond: Double, val framesPerSecond: Double) {
        companion object {
            fun of(file: File): Source = extract(file, "video/") { extractor, format ->
                val times = mutableListOf<Long>()
                var bytes = 0L
                while (extractor.sampleTrackIndex >= 0) {
                    times += extractor.sampleTime
                    bytes += extractor.sampleSize
                    extractor.advance()
                }
                times.sort()
                val rate = if (times.size > 1 && times.last() > times.first()) (times.size - 1) * 1e6 / (times.last() - times.first()) else 30.0
                // The newer kinds of video look the same with about half the bytes.
                val worth = if (format.getString(MediaFormat.KEY_MIME) == AVC) 1 else 2
                Source(times, worth * bytes * 8.0 * rate / times.size.coerceAtLeast(1), rate)
            } ?: throw IOException("The video has no pictures")
        }
    }

    private class Encoder(first: Picture, source: Source, private val original: File, copy: File) : AutoCloseable {
        private val codec = MediaCodec.createEncoderByType(AVC)
        private val muxer = MediaMuxer(copy.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        private val done = MediaCodec.BufferInfo()
        private val able = codec.codecInfo.getCapabilitiesForType(AVC).videoCapabilities!!
        // Video needs a round number of pixels each way. Rounded down, so the picture always fills it.
        private val width = first.width / able.widthAlignment * able.widthAlignment
        private val height = first.height / able.heightAlignment * able.heightAlignment
        private var video = -1
        private var sound = -1
        private var lastAnswer = System.nanoTime()

        init {
            try {
                codec.configure(MediaFormat.createVideoFormat(AVC, width, height).apply {
                    setInteger(MediaFormat.KEY_COLOR_FORMAT, CodecCapabilities.COLOR_FormatYUV420Flexible)
                    setInteger(MediaFormat.KEY_BIT_RATE, able.bitrateRange.clamp(source.bitsPerSecond.roundToInt().coerceAtLeast(1_000_000)))
                    setInteger(MediaFormat.KEY_FRAME_RATE, source.framesPerSecond.roundToInt().coerceAtLeast(1))
                    setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                    setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
                    setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
                    setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
                }, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                codec.start()
            } catch (e: RuntimeException) {
                close()
                throw e
            }
        }

        fun add(picture: Picture, time: Long) {
            val place = room()
            // Asked for first, because it makes the image below it invalid.
            val size = codec.getInputBuffer(place)!!.capacity()
            draw(picture, codec.getInputImage(place) ?: throw IOException("The encoder takes no pictures"))
            codec.queueInputBuffer(place, 0, size, time, 0)
        }

        fun finish() {
            codec.queueInputBuffer(room(), 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            while (!write(WAIT)) checkPatience()
            if (sound >= 0) copySound()
            muxer.stop()
        }

        /** A free place for the next picture. What is finished is written meanwhile. */
        private fun room(): Int {
            while (true) {
                write(0)
                val place = codec.dequeueInputBuffer(WAIT)
                if (place >= 0) return place
                checkPatience()
            }
        }

        private fun checkPatience() {
            if (System.nanoTime() - lastAnswer > PATIENCE) throw IOException("The encoder stopped answering")
        }

        /** Writes what the encoder has finished. True when that was the last of it. */
        private fun write(wait: Long): Boolean {
            while (true) {
                val place = codec.dequeueOutputBuffer(done, wait)
                if (place == MediaCodec.INFO_TRY_AGAIN_LATER) return false
                lastAnswer = System.nanoTime()
                if (place == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    video = muxer.addTrack(codec.outputFormat)
                    extract(original, "audio/") { _, format -> sound = muxer.addTrack(format) }
                    muxer.start()
                }
                if (place < 0) continue
                // The description of the video is already in the format.
                if (done.size > 0 && done.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) muxer.writeSampleData(video, codec.getOutputBuffer(place)!!, done)
                codec.releaseOutputBuffer(place, false)
                if (done.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return true
            }
        }

        private fun copySound() = extract(original, "audio/") { extractor, _ ->
            val info = MediaCodec.BufferInfo()
            while (extractor.sampleTrackIndex >= 0) {
                val piece = ByteBuffer.allocateDirect(extractor.sampleSize.toInt())
                info.set(0, extractor.readSampleData(piece, 0), extractor.sampleTime, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                muxer.writeSampleData(sound, piece, info)
                extractor.advance()
            }
        }

        /** As light and two colours, which are half as large each way. BT.709, the colours of ordinary video. */
        private fun draw(picture: Picture, image: Image) {
            val (light, blue, red) = image.planes
            for (y in 0 until height) {
                val row = y * light.rowStride
                for (x in 0 until width) {
                    val c = picture.argb[y * picture.width + x]
                    light.buffer.put(row + x * light.pixelStride, (16.5 + 0.1826 * (c shr 16 and 255) + 0.6142 * (c shr 8 and 255) + 0.0620 * (c and 255)).toInt().toByte())
                }
            }
            for (y in 0 until height / 2) for (x in 0 until width / 2) {
                var r = 0
                var g = 0
                var b = 0
                for (i in 0..3) {
                    val c = picture.argb[(2 * y + i / 2) * picture.width + 2 * x + i % 2]
                    r += c shr 16 and 255
                    g += c shr 8 and 255
                    b += c and 255
                }
                blue.buffer.put(y * blue.rowStride + x * blue.pixelStride, (128.5 + (-0.1006 * r - 0.3386 * g + 0.4392 * b) / 4).toInt().toByte())
                red.buffer.put(y * red.rowStride + x * red.pixelStride, (128.5 + (0.4392 * r - 0.3989 * g - 0.0403 * b) / 4).toInt().toByte())
            }
        }

        override fun close() {
            codec.release()
            // It complains if it was never started, or has already been stopped.
            runCatching { muxer.release() }
        }
    }

    /** Null if the file has no track of that [kind]. */
    private fun <T> extract(file: File, kind: String, use: (MediaExtractor, MediaFormat) -> T): T? {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(file.path)
            val track = (0 until extractor.trackCount).firstOrNull { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith(kind) == true } ?: return null
            extractor.selectTrack(track)
            return use(extractor, extractor.getTrackFormat(track))
        } finally {
            extractor.release()
        }
    }
}
