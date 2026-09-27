package com.gecko.scan.arcapture

import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.google.ar.core.Camera
import com.google.ar.core.CameraConfig
import com.google.ar.core.CameraConfigFilter
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.LightEstimate
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.NotYetAvailableException
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicReference
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

/**
 * ARCore 세션 + 카메라 프리뷰 PlatformView.
 * - 액티비티 수명주기를 직접 관찰해 세션을 pause/resume 한다.
 * - resume 될 때마다 segment를 올린다(월드 원점이 바뀔 수 있음).
 * - 포즈는 약 10Hz로 EventChannel에 보낸다.
 * - capture 요청은 다음 GL 프레임에서 처리한다(포즈·이미지 같은 프레임).
 */
class ArCaptureView(
    private val activity: FlutterFragmentActivity,
    private val plugin: ArCapturePlugin,
) : PlatformView, GLSurfaceView.Renderer, DefaultLifecycleObserver {

    private data class CaptureRequest(val path: String, val result: MethodChannel.Result)

    private val surfaceView = GLSurfaceView(activity).apply {
        preserveEGLContextOnPause = true
        setEGLContextClientVersion(2)
        setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        setRenderer(this@ArCaptureView)
        renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
    }
    private val background = BackgroundRenderer()
    private val grabber = FrameGrabber()
    private val io = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingCapture = AtomicReference<CaptureRequest?>(null)

    @Volatile private var session: Session? = null
    @Volatile private var segment = 0
    private var textureBound = false
    private var viewportChanged = false
    private var viewWidth = 0
    private var viewHeight = 0
    private var resumedOnce = false
    private var lastEventNs = 0L
    private var disposed = false

    init {
        // 이미 RESUMED 상태면 addObserver가 즉시 onResume을 불러 세션을 시작한다.
        activity.lifecycle.addObserver(this)
    }

    override fun getView(): View = surfaceView

    override fun dispose() {
        if (disposed) return
        disposed = true
        activity.lifecycle.removeObserver(this)
        surfaceView.onPause()
        session?.pause()
        session?.close()
        session = null
        io.shutdown()
        pendingCapture.getAndSet(null)?.result?.error("DISPOSED", "촬영 화면이 닫혔습니다", null)
        plugin.onViewDisposed(this)
    }

    // ── 수명주기 ─────────────────────────────────────────────
    override fun onResume(owner: LifecycleOwner) = resumeSession()

    override fun onPause(owner: LifecycleOwner) = pauseSession()

    private fun resumeSession() {
        if (disposed) return
        try {
            val s = session ?: Session(activity).also {
                configure(it)
                session = it
            }
            s.resume()
            if (resumedOnce) segment += 1
            resumedOnce = true
            surfaceView.onResume()
        } catch (e: Exception) {
            plugin.sendEvent(
                mapOf(
                    "type" to "error",
                    "code" to "SESSION_FAILED",
                    "message" to (e.message ?: e.javaClass.simpleName),
                ),
            )
        }
    }

    private fun pauseSession() {
        if (disposed) return
        surfaceView.onPause()
        session?.pause()
    }

    private fun configure(s: Session) {
        val filter = CameraConfigFilter(s).setFacingDirection(CameraConfig.FacingDirection.BACK)
        s.getSupportedCameraConfigs(filter)
            .maxByOrNull { it.imageSize.width.toLong() * it.imageSize.height }
            ?.let { s.cameraConfig = it }
        val config = Config(s).apply {
            focusMode = Config.FocusMode.AUTO
            // BLOCKING: update()가 새 카메라 프레임(약 30fps)까지 기다린다.
            // 120Hz 화면에서 불필요한 갱신·재그리기로 발열이 나는 것을 막는다.
            updateMode = Config.UpdateMode.BLOCKING
            lightEstimationMode = Config.LightEstimationMode.AMBIENT_INTENSITY
            planeFindingMode = Config.PlaneFindingMode.DISABLED
        }
        s.configure(config)
    }

    // ── GL 렌더 루프 ─────────────────────────────────────────
    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        background.createOnGlThread()
        textureBound = false
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        GLES20.glViewport(0, 0, width, height)
        viewWidth = width
        viewHeight = height
        viewportChanged = true
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        val s = session ?: return
        if (!textureBound) {
            s.setCameraTextureName(background.textureId)
            textureBound = true
        }
        if (viewportChanged) {
            @Suppress("DEPRECATION")
            val rotation = activity.windowManager.defaultDisplay.rotation
            s.setDisplayGeometry(rotation, viewWidth, viewHeight)
            viewportChanged = false
        }
        val frame = try {
            s.update()
        } catch (e: Exception) {
            return
        }
        background.draw(frame)
        val camera = frame.camera
        handleCapture(frame, camera)
        maybeSendPose(frame, camera)
    }

    // ── 포즈 이벤트 ─────────────────────────────────────────
    private fun maybeSendPose(frame: Frame, camera: Camera) {
        val ts = frame.timestamp
        if (ts - lastEventNs < 100_000_000L) return
        lastEventNs = ts
        val pose = camera.pose
        val q = FloatArray(4)
        pose.getRotationQuaternion(q, 0)
        val light = frame.lightEstimate
        plugin.sendEvent(
            mapOf(
                "type" to "pose",
                "tracking" to trackingName(camera.trackingState),
                "failureReason" to failureName(camera.trackingFailureReason),
                "position" to listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble()),
                "rotation" to q.map { it.toDouble() },
                "lightIntensity" to
                    if (light.state == LightEstimate.State.VALID) light.pixelIntensity.toDouble() else null,
                "timestampNs" to ts,
                "segment" to segment,
            ),
        )
    }

    private fun trackingName(s: TrackingState): String = when (s) {
        TrackingState.TRACKING -> "tracking"
        TrackingState.PAUSED -> "paused"
        TrackingState.STOPPED -> "stopped"
    }

    private fun failureName(r: TrackingFailureReason): String = when (r) {
        TrackingFailureReason.NONE -> "none"
        TrackingFailureReason.BAD_STATE -> "badState"
        TrackingFailureReason.INSUFFICIENT_LIGHT -> "insufficientLight"
        TrackingFailureReason.EXCESSIVE_MOTION -> "excessiveMotion"
        TrackingFailureReason.INSUFFICIENT_FEATURES -> "insufficientFeatures"
        TrackingFailureReason.CAMERA_UNAVAILABLE -> "cameraUnavailable"
        else -> "none"
    }

    // ── 촬영 ─────────────────────────────────────────────────
    fun requestCapture(path: String, result: MethodChannel.Result) {
        if (!pendingCapture.compareAndSet(null, CaptureRequest(path, result))) {
            result.error("BUSY", "이전 촬영을 처리 중입니다", null)
        }
    }

    private fun handleCapture(frame: Frame, camera: Camera) {
        val req = pendingCapture.getAndSet(null) ?: return
        if (camera.trackingState != TrackingState.TRACKING) {
            reply { req.result.error("NOT_TRACKING", "트래킹 중이 아닙니다", null) }
            return
        }
        val yuv: YuvFrame = try {
            val image = frame.acquireCameraImage()
            try {
                grabber.copyYuv(image)
            } finally {
                image.close()
            }
        } catch (e: NotYetAvailableException) {
            reply { req.result.error("NO_IMAGE", "카메라 이미지가 아직 없습니다", null) }
            return
        } catch (e: Exception) {
            reply { req.result.error("NO_IMAGE", e.message, null) }
            return
        }

        val intrinsics = camera.imageIntrinsics
        val focal = intrinsics.focalLength
        val principal = intrinsics.principalPoint
        val pose = camera.pose
        val q = FloatArray(4)
        pose.getRotationQuaternion(q, 0)
        val position = listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble())
        val rotation = q.map { it.toDouble() }
        val ts = frame.timestamp
        val seg = segment

        try {
            io.execute {
                try {
                    val sharpness = grabber.sharpness(yuv)
                    grabber.writeJpeg(yuv, req.path, 92)
                    val map = mapOf(
                        "path" to req.path,
                        "width" to yuv.width,
                        "height" to yuv.height,
                        "fx" to focal[0].toDouble(),
                        "fy" to focal[1].toDouble(),
                        "cx" to principal[0].toDouble(),
                        "cy" to principal[1].toDouble(),
                        "position" to position,
                        "rotation" to rotation,
                        "sharpness" to sharpness,
                        "timestampNs" to ts,
                        "segment" to seg,
                    )
                    reply { req.result.success(map) }
                } catch (e: Exception) {
                    reply { req.result.error("WRITE_FAILED", e.message, null) }
                }
            }
        } catch (e: RejectedExecutionException) {
            reply { req.result.error("DISPOSED", "촬영 화면이 닫혔습니다", null) }
        }
    }

    private fun reply(block: () -> Unit) {
        mainHandler.post(block)
    }
}
