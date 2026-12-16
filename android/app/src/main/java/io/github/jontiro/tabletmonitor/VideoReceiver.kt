package io.github.jontiro.tabletmonitor

import android.util.Log
import android.view.Surface
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket

/**
 * Receives raw Annex-B HEVC over TCP and feeds it to a [Decoder].
 * Reconnects every second until [stop] is called.
 */
class VideoReceiver(
    private val host: String,
    private val port: Int,
    private val surface: Surface,
    private val width: Int,
    private val height: Int,
) {
    @Volatile private var running = false
    @Volatile private var socket: Socket? = null
    private var thread: Thread? = null

    fun start() {
        running = true
        thread = Thread(::loop, "video-receiver").also { it.start() }
    }

    fun stop() {
        running = false
        socket?.close() // unblocks read()
        thread?.interrupt()
        thread?.join(STOP_TIMEOUT_MS)
        thread = null
    }

    private fun loop() {
        while (running) {
            try {
                Socket().use { s ->
                    socket = s
                    s.tcpNoDelay = true
                    s.connect(InetSocketAddress(host, port), CONNECT_TIMEOUT_MS)
                    Log.i(TAG, "connected to $host:$port")
                    receive(s)
                }
            } catch (e: IOException) {
                if (running) Log.i(TAG, "no video from $host:$port (${e.message}), retrying")
            } catch (e: IllegalStateException) {
                // MediaCodec errors (CodecException extends IllegalStateException).
                if (running) Log.e(TAG, "decoder error, retrying", e)
            } finally {
                socket = null
            }
            if (running) {
                try {
                    Thread.sleep(RETRY_DELAY_MS)
                } catch (e: InterruptedException) {
                    return
                }
            }
        }
    }

    private fun receive(s: Socket) {
        val decoder = Decoder(surface, width, height)
        try {
            val splitter = AnnexBSplitter(decoder::feed)
            val input = s.getInputStream()
            val chunk = ByteArray(READ_SIZE)
            while (running) {
                val n = input.read(chunk)
                if (n < 0) break
                splitter.push(chunk, n)
            }
        } finally {
            decoder.release()
        }
    }

    private companion object {
        const val TAG = "VideoReceiver"
        const val CONNECT_TIMEOUT_MS = 2000
        const val RETRY_DELAY_MS = 1000L
        const val STOP_TIMEOUT_MS = 1000L
        const val READ_SIZE = 64 * 1024
    }
}

/**
 * Splits an Annex-B byte stream into NAL units, start codes included.
 *
 * A unit is emitted when the next start code arrives, so the last unit of each frame waits
 * for the next frame: up to one frame of added latency. Length-prefixed framing (stage 4)
 * removes that.
 */
class AnnexBSplitter(private val onNal: (ByteArray, Int, Int) -> Unit) {
    private var buf = ByteArray(1 shl 20)
    private var len = 0

    fun push(data: ByteArray, count: Int) {
        ensureCapacity(len + count)
        System.arraycopy(data, 0, buf, len, count)
        len += count

        var start = findStartCode(0)
        if (start < 0) {
            // No start code yet; keep the last bytes in case one is split across reads.
            if (len > 3) compact(len - 3)
            return
        }
        while (true) {
            val next = findStartCode(start + 3)
            if (next < 0) break
            onNal(buf, start, next - start)
            start = next
        }
        compact(start)
    }

    /** Index of the next 00 00 01 at or after [from], moved back one byte for 00 00 00 01. */
    private fun findStartCode(from: Int): Int {
        var i = from
        while (i + 2 < len) {
            if (buf[i] == ZERO && buf[i + 1] == ZERO && buf[i + 2] == ONE) {
                return if (i > from && buf[i - 1] == ZERO) i - 1 else i
            }
            i++
        }
        return -1
    }

    /** Drops everything before [from]. */
    private fun compact(from: Int) {
        System.arraycopy(buf, from, buf, 0, len - from)
        len -= from
    }

    private fun ensureCapacity(needed: Int) {
        if (needed > buf.size) buf = buf.copyOf(maxOf(needed, buf.size * 2))
    }

    private companion object {
        const val ZERO: Byte = 0
        const val ONE: Byte = 1
    }
}
