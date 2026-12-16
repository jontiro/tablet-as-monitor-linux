package io.github.jontiro.tabletmonitor

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Defaults and wire formats shared with the laptop side. See docs/5-custom-client.md. */
object Protocol {
    /** 127.0.0.1 works through `adb reverse`; over USB tethering pass the laptop's IP. */
    const val DEFAULT_HOST = "127.0.0.1"
    const val DEFAULT_VIDEO_PORT = 5555
    const val DEFAULT_INPUT_PORT = 5556
    const val DEFAULT_WIDTH = 2560
    const val DEFAULT_HEIGHT = 1600

    const val VIDEO_MIME = "video/hevc"

    // Input message: 16 bytes, little-endian.
    const val INPUT_MESSAGE_SIZE = 16

    const val ACTION_DOWN = 0
    const val ACTION_MOVE = 1
    const val ACTION_UP = 2
    const val ACTION_HOVER = 3
    const val ACTION_CANCEL = 4
    const val ACTION_HOVER_EXIT = 5

    const val TOOL_FINGER = 0
    const val TOOL_STYLUS = 1
    const val TOOL_ERASER = 2
    const val TOOL_MOUSE = 3

    const val BUTTON_STYLUS_PRIMARY = 1 shl 0
    const val BUTTON_STYLUS_SECONDARY = 1 shl 1

    fun encodeInput(
        action: Int,
        tool: Int,
        pointerId: Int,
        buttons: Int,
        x: Float,
        y: Float,
        pressure: Float,
    ): ByteArray =
        ByteBuffer.allocate(INPUT_MESSAGE_SIZE)
            .order(ByteOrder.LITTLE_ENDIAN)
            .put(action.toByte())
            .put(tool.toByte())
            .put(pointerId.coerceIn(0, 255).toByte())
            .put(buttons.toByte())
            .putFloat(x.coerceIn(0f, 1f))
            .putFloat(y.coerceIn(0f, 1f))
            .putFloat(pressure.coerceIn(0f, 1f))
            .array()

    // HEVC NAL unit types that carry parameter sets (VPS, SPS, PPS).
    private const val NAL_VPS = 32
    private const val NAL_PPS = 34

    /** NAL unit type of an Annex-B unit that starts with a 3- or 4-byte start code, or -1. */
    fun hevcNalType(data: ByteArray, offset: Int, length: Int): Int {
        val end = offset + length
        var i = offset
        while (i < end && data[i] == 0.toByte()) i++
        // data[i] should now be the 0x01 that ends the start code.
        if (i + 1 >= end || data[i] != 1.toByte()) return -1
        return (data[i + 1].toInt() shr 1) and 0x3F
    }

    fun isParameterSet(nalType: Int): Boolean = nalType in NAL_VPS..NAL_PPS
}
