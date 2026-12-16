package io.github.jontiro.tabletmonitor

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Bundle
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager

/**
 * Full-screen video surface. Settings come from intent extras, e.g.
 * `adb shell am start -n io.github.jontiro.tabletmonitor/.MainActivity --es host 10.0.0.2`
 */
class MainActivity : Activity(), SurfaceHolder.Callback {
    private lateinit var surfaceView: SurfaceView
    private var video: VideoReceiver? = null
    private var input: InputSender? = null

    private var host = Protocol.DEFAULT_HOST
    private var videoPort = Protocol.DEFAULT_VIDEO_PORT
    private var inputPort = Protocol.DEFAULT_INPUT_PORT
    private var width = Protocol.DEFAULT_WIDTH
    private var height = Protocol.DEFAULT_HEIGHT

    @SuppressLint("ClickableViewAccessibility") // a remote screen has no click semantics
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent.extras?.let { extras ->
            host = extras.getString("host") ?: host
            videoPort = extras.getInt("video_port", videoPort)
            inputPort = extras.getInt("input_port", inputPort)
            width = extras.getInt("width", width)
            height = extras.getInt("height", height)
        }

        surfaceView = SurfaceView(this)
        setContentView(surfaceView)
        surfaceView.holder.addCallback(this)

        // Finger and pen contact.
        surfaceView.setOnTouchListener { view, event ->
            input?.send(event, view.width, view.height)
            true
        }
        // S Pen hovering above the screen.
        surfaceView.setOnGenericMotionListener { view, event ->
            input?.send(event, view.width, view.height)
            true
        }

        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        hideSystemBars()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) hideSystemBars()
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        video = VideoReceiver(host, videoPort, holder.surface, width, height).also { it.start() }
        input = InputSender(host, inputPort).also { it.start() }
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = Unit

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        video?.stop()
        video = null
        input?.stop()
        input = null
    }

    private fun hideSystemBars() {
        window.setDecorFitsSystemWindows(false)
        window.insetsController?.let {
            it.hide(WindowInsets.Type.systemBars())
            it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
    }
}
