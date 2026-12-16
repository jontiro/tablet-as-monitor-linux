package io.github.jontiro.tabletmonitor

import android.util.Log
import android.view.MotionEvent
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit

/**
 * Sends touch and pen events to the laptop as 16-byte messages over TCP.
 * Events are dropped while disconnected or when the queue is full: stale input is useless.
 *
 * The laptop side (a uinput server) is not written yet; see docs/5-custom-client.md.
 */
class InputSender(private val host: String, private val port: Int) {
    private val queue = ArrayBlockingQueue<ByteArray>(QUEUE_SIZE)
    @Volatile private var running = false
    @Volatile private var connected = false
    @Volatile private var socket: Socket? = null
    private var thread: Thread? = null

    fun start() {
        running = true
        thread = Thread(::loop, "input-sender").also { it.start() }
    }

    fun stop() {
        running = false
        socket?.close()
        thread?.interrupt()
        thread?.join(STOP_TIMEOUT_MS)
        thread = null
    }

    /** Queues one message per pointer in [event]. Coordinates are normalized to the view. */
    fun send(event: MotionEvent, viewWidth: Int, viewHeight: Int) {
        if (!connected || viewWidth == 0 || viewHeight == 0) return
        val masked = event.actionMasked
        val action = when (masked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> Protocol.ACTION_DOWN
            MotionEvent.ACTION_MOVE -> Protocol.ACTION_MOVE
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> Protocol.ACTION_UP
            MotionEvent.ACTION_HOVER_ENTER, MotionEvent.ACTION_HOVER_MOVE -> Protocol.ACTION_HOVER
            MotionEvent.ACTION_HOVER_EXIT -> Protocol.ACTION_HOVER_EXIT
            MotionEvent.ACTION_CANCEL -> Protocol.ACTION_CANCEL
            else -> return
        }
        val pointerChange =
            masked == MotionEvent.ACTION_POINTER_DOWN || masked == MotionEvent.ACTION_POINTER_UP
        val buttons = buttonsOf(event.buttonState)

        for (i in 0 until event.pointerCount) {
            // On a pointer down/up, only the pointer at actionIndex changes; the others moved.
            val pointerAction =
                if (pointerChange && i != event.actionIndex) Protocol.ACTION_MOVE else action
            val message = Protocol.encodeInput(
                action = pointerAction,
                tool = toolOf(event.getToolType(i)),
                pointerId = event.getPointerId(i),
                buttons = buttons,
                x = event.getX(i) / viewWidth,
                y = event.getY(i) / viewHeight,
                pressure = event.getPressure(i),
            )
            queue.offer(message)
        }
    }

    private fun loop() {
        while (running) {
            try {
                Socket().use { s ->
                    socket = s
                    s.tcpNoDelay = true
                    s.connect(InetSocketAddress(host, port), CONNECT_TIMEOUT_MS)
                    Log.i(TAG, "connected to $host:$port")
                    queue.clear()
                    connected = true
                    val out = s.getOutputStream()
                    while (running) {
                        val message = queue.poll(POLL_TIMEOUT_MS, TimeUnit.MILLISECONDS) ?: continue
                        out.write(message)
                    }
                }
            } catch (e: IOException) {
                if (running) Log.i(TAG, "no input server at $host:$port (${e.message}), retrying")
            } catch (e: InterruptedException) {
                return
            } finally {
                connected = false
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

    private fun toolOf(toolType: Int): Int = when (toolType) {
        MotionEvent.TOOL_TYPE_STYLUS -> Protocol.TOOL_STYLUS
        MotionEvent.TOOL_TYPE_ERASER -> Protocol.TOOL_ERASER
        MotionEvent.TOOL_TYPE_MOUSE -> Protocol.TOOL_MOUSE
        else -> Protocol.TOOL_FINGER
    }

    private fun buttonsOf(state: Int): Int {
        var buttons = 0
        if (state and MotionEvent.BUTTON_STYLUS_PRIMARY != 0) buttons = buttons or Protocol.BUTTON_STYLUS_PRIMARY
        if (state and MotionEvent.BUTTON_STYLUS_SECONDARY != 0) buttons = buttons or Protocol.BUTTON_STYLUS_SECONDARY
        return buttons
    }

    private companion object {
        const val TAG = "InputSender"
        const val QUEUE_SIZE = 256
        const val CONNECT_TIMEOUT_MS = 2000
        const val RETRY_DELAY_MS = 1000L
        const val STOP_TIMEOUT_MS = 1000L
        const val POLL_TIMEOUT_MS = 100L
    }
}
