package com.gecko.scan.arcapture

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.ar.core.ArCoreApk
import com.google.ar.core.exceptions.UnavailableException
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** AR 촬영 채널 등록 + PlatformView 팩토리. MainActivity에서 한 번 생성한다. */
class ArCapturePlugin(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val VIEW_TYPE = "gecko/ar_capture_view"
        private const val METHOD_CHANNEL = "gecko/ar_capture"
        private const val EVENT_CHANNEL = "gecko/ar_capture/events"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var activeView: ArCaptureView? = null

    /** 마지막 칠하기 설정 — 화면이 나중에 만들어져도 적용한다. */
    var paintMode = SurfacePaint.MODE_OFF
        private set
    var paintColors: List<Int>? = null
        private set

    init {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    val viewFactory: PlatformViewFactory =
        object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                val view = ArCaptureView(activity, this@ArCapturePlugin)
                activeView = view
                return view
            }
        }

    fun onViewDisposed(view: ArCaptureView) {
        if (activeView === view) activeView = null
    }

    fun sendEvent(event: Map<String, Any?>) {
        mainHandler.post { eventSink?.success(event) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkAvailability" -> result.success(availability())
            "requestInstall" -> result.success(requestInstall())
            "capture" -> {
                val path = call.argument<String>("path")
                val view = activeView
                when {
                    path == null -> result.error("BAD_ARGS", "path가 없습니다", null)
                    view == null -> result.error("NO_VIEW", "촬영 화면이 준비되지 않았습니다", null)
                    else -> view.requestCapture(path, call.argument<Int>("burst") ?: 3, result)
                }
            }
            "hitTest" -> {
                val view = activeView
                val x = call.argument<Double>("x")
                val y = call.argument<Double>("y")
                when {
                    view == null -> result.error("NO_VIEW", "촬영 화면이 준비되지 않았습니다", null)
                    x == null || y == null -> result.error("BAD_ARGS", "x, y가 없습니다", null)
                    else -> view.requestHit(x.toFloat(), y.toFloat(), result)
                }
            }
            "setRoom" -> {
                val angle = (call.argument<Double>("angle") ?: 0.0).toFloat()
                val raw = call.argument<List<List<Double>>>("walls") ?: emptyList()
                val walls = raw.filter { it.size == 4 }.map { w -> FloatArray(4) { w[it].toFloat() } }
                activeView?.setRoom(angle, walls)
                result.success(null)
            }
            "setPaint" -> {
                paintMode = when (call.argument<String>("mode")) {
                    "scan" -> SurfacePaint.MODE_SCAN
                    "coverage" -> SurfacePaint.MODE_COVERAGE
                    else -> SurfacePaint.MODE_OFF
                }
                call.argument<List<Number>>("colors")?.let { list -> paintColors = list.map { it.toInt() } }
                activeView?.setPaint(paintMode, paintColors)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun availability(): String {
        val a = ArCoreApk.getInstance().checkAvailability(activity)
        return when {
            a == ArCoreApk.Availability.SUPPORTED_INSTALLED -> "supported"
            a == ArCoreApk.Availability.SUPPORTED_APK_TOO_OLD ||
                a == ArCoreApk.Availability.SUPPORTED_NOT_INSTALLED -> "needsInstall"
            a.isTransient -> "checking"
            else -> "unsupported"
        }
    }

    private fun requestInstall(): String = try {
        when (ArCoreApk.getInstance().requestInstall(activity, true)) {
            ArCoreApk.InstallStatus.INSTALLED -> "installed"
            ArCoreApk.InstallStatus.INSTALL_REQUESTED -> "requested"
            else -> "failed"
        }
    } catch (e: UnavailableException) {
        "failed"
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}
