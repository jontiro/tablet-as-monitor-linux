package io.github.jontiro.tabletmonitor

import android.media.MediaCodec
import android.media.MediaFormat
import android.util.Log
import android.view.Surface

/**
 * HEVC hardware decoder that renders straight to [surface].
 *
 * Fed one Annex-B NAL unit at a time from a single thread. Frames are shown as soon as they
 * are decoded: there is no buffering or presentation clock, which keeps latency minimal.
 */
class Decoder(surface: Surface, width: Int, height: Int) {
    private val codec = MediaCodec.createDecoderByType(Protocol.VIDEO_MIME)
    private val info = MediaCodec.BufferInfo()

    /** The decoder cannot start mid-stream: drop everything until the first parameter sets. */
    private var sawParameterSets = false

    init {
        val format = MediaFormat.createVideoFormat(Protocol.VIDEO_MIME, width, height).apply {
            setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
            setInteger(MediaFormat.KEY_PRIORITY, 0) // real time
        }
        codec.configure(format, surface, null, 0)
        codec.start()
    }

    fun feed(data: ByteArray, offset: Int, length: Int) {
        val nalType = Protocol.hevcNalType(data, offset, length)
        val isConfig = Protocol.isParameterSet(nalType)
        if (!sawParameterSets) {
            if (!isConfig) return
            sawParameterSets = true
        }

        val index = waitForInputBuffer() ?: run {
            Log.w(TAG, "decoder is behind, dropping NAL type $nalType")
            return
        }
        val buffer = codec.getInputBuffer(index) ?: return
        buffer.clear()
        buffer.put(data, offset, length)
        val flags = if (isConfig) MediaCodec.BUFFER_FLAG_CODEC_CONFIG else 0
        codec.queueInputBuffer(index, 0, length, System.nanoTime() / 1000, flags)
        drain()
    }

    fun release() {
        try {
            codec.stop()
        } catch (e: IllegalStateException) {
            Log.w(TAG, "stop failed", e)
        }
        codec.release()
    }

    /** Waits up to ~0.5 s for a free input buffer, rendering output meanwhile. */
    private fun waitForInputBuffer(): Int? {
        repeat(INPUT_ATTEMPTS) {
            val index = codec.dequeueInputBuffer(INPUT_TIMEOUT_US)
            if (index >= 0) return index
            drain()
        }
        return null
    }

    /** Renders every decoded frame that is ready, without waiting. */
    private fun drain() {
        while (true) {
            val index = codec.dequeueOutputBuffer(info, 0)
            when {
                index >= 0 -> codec.releaseOutputBuffer(index, true)
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> return
                else -> Unit // format or buffers changed: keep draining
            }
        }
    }

    private companion object {
        const val TAG = "Decoder"
        const val INPUT_TIMEOUT_US = 10_000L
        const val INPUT_ATTEMPTS = 50
    }
}
