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
