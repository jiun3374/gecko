package com.gecko.scan.arcapture

import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.google.ar.core.Camera
import com.google.ar.core.CameraConfig
import com.google.ar.core.CameraConfigFilter
import com.google.ar.core.Config
import com.google.ar.core.Coordinates2d
import com.google.ar.core.DepthPoint
import com.google.ar.core.Frame
import com.google.ar.core.LightEstimate
import com.google.ar.core.Plane
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import java.nio.ByteOrder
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
 * - 촬영 칠하기([SurfacePaint])를 매 프레임 카메라 화면 위에 그린다.
 */
class ArCaptureView(
    private val activity: FlutterFragmentActivity,
    private val plugin: ArCapturePlugin,
) : PlatformView, GLSurfaceView.Renderer, DefaultLifecycleObserver {

    private data class CaptureRequest(
        val path: String,
        val result: MethodChannel.Result,
        val burst: Int,
    )

    /** 연속 촬영 후보 한 장 — 이미지와 그 순간의 포즈·intrinsics. */
    private class Candidate(
        val yuv: YuvFrame,
        val fx: Double,
        val fy: Double,
        val cx: Double,
        val cy: Double,
        val position: List<Double>,
        val rotation: List<Double>,
        val timestampNs: Long,
        val segment: Int,
        val camToWorld: FloatArray,
        val depth: SurfacePaint.DepthSample?,
        val exifOrientation: Int,
    )

    /** GL 스레드에서만 다루는 진행 중 연속 촬영. */
    private class Burst(val request: CaptureRequest) {
        val candidates = mutableListOf<Candidate>()
        var misses = 0
    }

    private val surfaceView = GLSurfaceView(activity).apply {
        preserveEGLContextOnPause = true
        setEGLContextClientVersion(2)
        setEGLConfigChooser(8, 8, 8, 8, 16, 0)
        setRenderer(this@ArCaptureView)
        renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY
    }
    private val background = BackgroundRenderer()
    // GL 스레드 전용
    private val paint = SurfacePaint()
    private val paintRenderer = PaintRenderer(paint)
    private var lastDepth: SurfacePaint.DepthSample? = null
    private val grabber = FrameGrabber()
    private val io = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingCapture = AtomicReference<CaptureRequest?>(null)

    /** 화면 한 점이 가리키는 3D 지점 요청(모서리 찍기). 다음 GL 프레임에서 hitTest 한다. */
    private class HitRequest(val x: Float, val y: Float, val result: MethodChannel.Result)
    private val pendingHit = AtomicReference<HitRequest?>(null)

    @Volatile private var session: Session? = null
    @Volatile private var segment = 0
    private var textureBound = false
    private var viewportChanged = false
    private var viewWidth = 0
    private var viewHeight = 0
    private var resumedOnce = false
    private var lastEventNs = 0L
    private var disposed = false
    private var collecting: Burst? = null
    private var depthSupported = false
    private var sensorOrientation = 90 // 대부분의 후면 카메라. configure()에서 실제 값으로
    private var lastCoverageNs = 0L
    private var lastPlanesNs = 0L

    companion object {
        // 커버리지 격자(깊이 이미지를 이 칸 수로 샘플) — 설계: docs/superpowers/specs/2026-09-28-coverage-overlay-design.md
        private const val COV_COLS = 32
        private const val COV_ROWS = 24
        private const val COV_INTERVAL_NS = 200_000_000L // 약 5Hz
        private const val MAX_DEPTH_MM = 8000
        private const val MAX_POINTS = 400
        private const val PLANES_INTERVAL_NS = 500_000_000L // 2Hz
        private const val MAX_PLANE_VERTICES = 48
    }

    init {
        setPaint(plugin.paintMode, plugin.paintColors)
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
        // GL 스레드는 위 onPause에서 멈췄으므로 여기서 읽어도 안전하다.
        collecting?.request?.result?.error("DISPOSED", "촬영 화면이 닫혔습니다", null)
        collecting = null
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
            if (resumedOnce) {
                segment += 1
                // 새 segment는 월드 원점이 다를 수 있다 → 칠하기를 처음부터.
                surfaceView.queueEvent {
                    paint.clear()
                    lastDepth = null
                }
            }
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
            // 공간 인식(바닥·벽) — 설계: docs/superpowers/specs/2026-09-28-guided-room-capture-design.md
            planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
            // 촬영 커버리지용 깊이(동작 기반 추정). 미지원 기기는 특징점으로 대체.
            if (s.isDepthModeSupported(Config.DepthMode.AUTOMATIC)) {
                depthMode = Config.DepthMode.AUTOMATIC
                depthSupported = true
                // 깊이가 되면 표면 타일(방 방향 바둑판)만 그린다 — 평면 타일과 줄이 어긋나 겹쳐 보이지 않게
                surfaceView.queueEvent { paint.usePlaneTiles = false }
            }
        }
        s.configure(config)
        sensorOrientation = try {
            val cm = activity.getSystemService(android.content.Context.CAMERA_SERVICE) as android.hardware.camera2.CameraManager
            cm.getCameraCharacteristics(s.cameraConfig.cameraId)
                .get(android.hardware.camera2.CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        } catch (e: Exception) {
            90
        }
    }

    // ── GL 렌더 루프 ─────────────────────────────────────────
    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        background.createOnGlThread()
        paintRenderer.createOnGlThread()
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
        if (camera.trackingState == TrackingState.TRACKING) {
            if (depthSupported) updatePaintDepth(frame)
            val view = FloatArray(16)
            camera.getViewMatrix(view, 0)
            paintRenderer.draw(viewProjection(camera), view, viewWidth, viewHeight)
        }
        handleCapture(frame, camera)
        handleHit(frame, camera)
        maybeSendPose(frame, camera)
        maybeSendCoverage(frame, camera)
        maybeSendPlanes(frame, camera, s)
    }

    /** 칠하기 가림 처리용: 이번 프레임 깊이 이미지를 텍스처로, 화면→깊이 텍스처 좌표 변환도 갱신 */
    private val uvIn = floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f)
    private val uvOut = FloatArray(6)
    private fun updatePaintDepth(frame: Frame) {
        try {
            frame.transformCoordinates2d(
                Coordinates2d.VIEW_NORMALIZED, uvIn, Coordinates2d.TEXTURE_NORMALIZED, uvOut,
            )
            paintRenderer.setUvTransform(uvOut[0], uvOut[1], uvOut[2], uvOut[3], uvOut[4], uvOut[5])
            val img = frame.acquireDepthImage16Bits()
            try {
                paintRenderer.uploadDepth(img)
            } finally {
                img.close()
            }
        } catch (e: Exception) {
            // 아직 깊이 없음(움직이기 전) 등 — 이전 깊이로 그린다
        }
    }

    // ── 촬영 커버리지 ─────────────────────────────────────────
    private fun maybeSendCoverage(frame: Frame, camera: Camera) {
        if (camera.trackingState != TrackingState.TRACKING) return
        val ts = frame.timestamp
        if (ts - lastCoverageNs < COV_INTERVAL_NS) return
        lastCoverageNs = ts
        val event = (if (depthSupported) depthCoverage(frame, camera) else null)
            ?: pointCoverage(frame, camera)
            ?: return
        plugin.sendEvent(event)
    }

    private fun poseFields(frame: Frame, camera: Camera): Map<String, Any?> {
        val pose = camera.pose
        val q = FloatArray(4)
        pose.getRotationQuaternion(q, 0)
        return mapOf(
            "position" to listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble()),
            "rotation" to q.map { it.toDouble() },
            "timestampNs" to frame.timestamp,
            "segment" to segment,
        )
    }

    /** 깊이 이미지를 격자로 샘플 → 칸마다 월드 좌표·화면 좌표·깊이(m). 깊이 없으면 null. */
    private fun depthCoverage(frame: Frame, camera: Camera): Map<String, Any?>? {
        val image = try {
            frame.acquireDepthImage16Bits()
        } catch (e: Exception) {
            return null // 아직 없음(움직이기 전) 등
        }
        try {
            val w = image.width
            val h = image.height
            val plane = image.planes[0]
            val buf = plane.buffer.order(ByteOrder.LITTLE_ENDIAN)
            val rowStride = plane.rowStride
            val pixelStride = plane.pixelStride
            // 깊이 이미지는 카메라 텍스처와 정렬 → 텍스처 intrinsics를 깊이 해상도로 축소
            val intr = camera.textureIntrinsics
            val dims = intr.imageDimensions
            val focal = intr.focalLength
            val pp = intr.principalPoint
            val sx = w.toFloat() / dims[0]
            val sy = h.toFloat() / dims[1]
            val fx = focal[0] * sx
            val fy = focal[1] * sy
            val cx = pp[0] * sx
            val cy = pp[1] * sy

            val n = COV_COLS * COV_ROWS
            val world = FloatArray(n * 3)
            val texCoords = FloatArray(n * 2)
            val depthM = FloatArray(n) // 측정 없는 칸은 0
            val m = FloatArray(16)
            camera.pose.toMatrix(m, 0) // 열 우선, camera -> world
            for (r in 0 until COV_ROWS) {
                for (c in 0 until COV_COLS) {
                    val i = r * COV_COLS + c
                    val nu = (c + 0.5f) / COV_COLS
                    val nv = (r + 0.5f) / COV_ROWS
                    texCoords[i * 2] = nu
                    texCoords[i * 2 + 1] = nv
                    val u = nu * w
                    val v = nv * h
                    val px = u.toInt().coerceIn(0, w - 1)
                    val py = v.toInt().coerceIn(0, h - 1)
                    val mm = buf.getShort(py * rowStride + px * pixelStride).toInt() and 0xFFFF
                    if (mm == 0 || mm > MAX_DEPTH_MM) {
                        world[i * 3] = Float.NaN
                        world[i * 3 + 1] = Float.NaN
                        world[i * 3 + 2] = Float.NaN
                        continue
                    }
                    val d = mm / 1000f
                    depthM[i] = d
                    // GL 카메라 좌표(+y 위, -z 전방)
                    val x = (u - cx) / fx * d
                    val y = -(v - cy) / fy * d
                    val z = -d
                    world[i * 3] = m[0] * x + m[4] * y + m[8] * z + m[12]
                    world[i * 3 + 1] = m[1] * x + m[5] * y + m[9] * z + m[13]
                    world[i * 3 + 2] = m[2] * x + m[6] * y + m[10] * z + m[14]
                }
            }
            // 칠하기: 물건에 가린 칸 숨기기 + 사진 가림 검사용으로 보관
            val sample = SurfacePaint.DepthSample(
                m, COV_COLS, COV_ROWS, depthM,
                fx * COV_COLS / w, fy * COV_ROWS / h, cx * COV_COLS / w, cy * COV_ROWS / h,
            )
            lastDepth = sample
            paint.updateVisibility(sample)
            // 본 표면을 모두 칠한다(평면으로 안 잡히는 흰 벽·구석·가구까지)
            paint.addSurfels(world, COV_COLS, COV_ROWS, floatArrayOf(m[12], m[13], m[14]))
            val screen = FloatArray(n * 2)
            frame.transformCoordinates2d(
                Coordinates2d.TEXTURE_NORMALIZED, texCoords,
                Coordinates2d.VIEW_NORMALIZED, screen,
            )
            return mapOf(
                "type" to "coverage",
                "mode" to "depth",
                "cols" to COV_COLS,
                "rows" to COV_ROWS,
                "world" to world,
                "screen" to screen,
                "depth" to depthM,
                // 격자 칸 단위 intrinsics (가림 검사용)
                "depthFx" to (fx * COV_COLS / w).toDouble(),
                "depthFy" to (fy * COV_ROWS / h).toDouble(),
                "depthCx" to (cx * COV_COLS / w).toDouble(),
                "depthCy" to (cy * COV_ROWS / h).toDouble(),
            ) + poseFields(frame, camera)
        } catch (e: Exception) {
            return null
        } finally {
            image.close()
        }
    }

    /** 깊이 미지원 기기: ARCore 특징점을 화면에 투영(가림 검사 없음). */
    private fun pointCoverage(frame: Frame, camera: Camera): Map<String, Any?>? {
        val cloud = try {
            frame.acquirePointCloud()
        } catch (e: Exception) {
            return null
        }
        try {
            val pts = cloud.points
            val n = minOf(pts.remaining() / 4, MAX_POINTS)
            if (n == 0) return null
            val view = FloatArray(16)
            val proj = FloatArray(16)
            val vp = FloatArray(16)
            camera.getViewMatrix(view, 0)
            camera.getProjectionMatrix(proj, 0, 0.05f, 50f)
            Matrix.multiplyMM(vp, 0, proj, 0, view, 0)
            val world = FloatArray(n * 3)
            val screen = FloatArray(n * 2)
            val v4 = FloatArray(4)
            val out = FloatArray(4)
            for (i in 0 until n) {
                val x = pts.get(i * 4)
                val y = pts.get(i * 4 + 1)
                val z = pts.get(i * 4 + 2)
                world[i * 3] = x
                world[i * 3 + 1] = y
                world[i * 3 + 2] = z
                v4[0] = x
                v4[1] = y
                v4[2] = z
                v4[3] = 1f
                Matrix.multiplyMV(out, 0, vp, 0, v4, 0)
                if (out[3] <= 0f) {
                    screen[i * 2] = -1f
                    screen[i * 2 + 1] = -1f
                } else {
                    screen[i * 2] = (out[0] / out[3] + 1f) / 2f
                    screen[i * 2 + 1] = (1f - out[1] / out[3]) / 2f
                }
            }
            return mapOf(
                "type" to "coverage",
                "mode" to "points",
                "cols" to n,
                "rows" to 1,
                "world" to world,
                "screen" to screen,
            ) + poseFields(frame, camera)
        } catch (e: Exception) {
            return null
        } finally {
            cloud.close()
        }
    }

    // ── 포즈 이벤트 ─────────────────────────────────────────
    private fun maybeSendPose(frame: Frame, camera: Camera) {
        val ts = frame.timestamp
        // 약 30Hz — 멈춤(흐림 방지) 판정을 촘촘하게 하려고.
        if (ts - lastEventNs < 30_000_000L) return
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
                "featureCount" to featureCount(frame),
                "viewProj" to viewProjection(camera),
            ),
        )
    }

    /** 화면 투영 행렬(projection × view, 열 우선 16개). Flutter가 3D 점을 화면에 그릴 때 쓴다. */
    private fun viewProjection(camera: Camera): FloatArray {
        val view = FloatArray(16)
        val proj = FloatArray(16)
        val vp = FloatArray(16)
        camera.getViewMatrix(view, 0)
        camera.getProjectionMatrix(proj, 0, 0.05f, 50f)
        Matrix.multiplyMM(vp, 0, proj, 0, view, 0)
        return vp
    }

    // ── 공간 인식: 평면 ─────────────────────────────────────────
    private fun maybeSendPlanes(frame: Frame, camera: Camera, s: Session) {
        if (camera.trackingState != TrackingState.TRACKING) return
        val ts = frame.timestamp
        if (ts - lastPlanesNs < PLANES_INTERVAL_NS) return
        lastPlanesNs = ts
        val list = ArrayList<Map<String, Any?>>()
        val inputs = ArrayList<SurfacePaint.PlaneInput>()
        try {
            for (plane in s.getAllTrackables(Plane::class.java)) {
                if (plane.trackingState != TrackingState.TRACKING || plane.subsumedBy != null) continue
                val kind = when (plane.type) {
                    Plane.Type.HORIZONTAL_UPWARD_FACING -> "floor"
                    Plane.Type.HORIZONTAL_DOWNWARD_FACING -> "ceiling"
                    Plane.Type.VERTICAL -> "wall"
                    else -> "other"
                }
                val pose = plane.centerPose
                val local = plane.polygon // x,z 쌍(평면 좌표)
                val count = local.remaining() / 2
                if (count < 3) continue
                val stride = maxOf(1, count / MAX_PLANE_VERTICES)
                val out = ArrayList<Float>()
                val tmp = FloatArray(3)
                var i = 0
                while (i < count) {
                    tmp[0] = local.get(i * 2)
                    tmp[1] = 0f
                    tmp[2] = local.get(i * 2 + 1)
                    val w = pose.transformPoint(tmp)
                    out.add(w[0]); out.add(w[1]); out.add(w[2])
                    i += stride
                }
                val normal = pose.getTransformedAxis(1, 1f) // 평면 y축 = 법선
                val paintKind = when (kind) {
                    "floor" -> SurfacePaint.FLOOR
                    "wall" -> SurfacePaint.WALL
                    else -> -1
                }
                if (paintKind >= 0) {
                    inputs.add(
                        SurfacePaint.PlaneInput(
                            paintKind,
                            floatArrayOf(pose.tx(), pose.ty(), pose.tz()),
                            normal,
                            out.toFloatArray(),
                        ),
                    )
                }
                list.add(
                    mapOf(
                        "id" to System.identityHashCode(plane),
                        "kind" to kind,
                        "center" to listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble()),
                        "normal" to normal.map { it.toDouble() },
                        "polygon" to out.toFloatArray(),
                    ),
                )
            }
        } catch (e: Exception) {
            return
        }
        paint.updatePlanes(inputs)
        val (total, done) = paint.stats()
        plugin.sendEvent(
            mapOf(
                "type" to "paint",
                "total" to total,
                "done" to done,
                "timestampNs" to ts,
                "segment" to segment,
            ),
        )
        plugin.sendEvent(
            mapOf(
                "type" to "planes",
                "planes" to list,
                "timestampNs" to ts,
                "segment" to segment,
            ),
        )
    }

    /** ARCore가 이 프레임에서 추적 중인 특징점 수. 무늬 없는 면 경고용. */
    private fun featureCount(frame: Frame): Int? = try {
        val cloud = frame.acquirePointCloud()
        try {
            cloud.points.remaining() / 4
        } finally {
            cloud.close()
        }
    } catch (e: Exception) {
        null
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

    // ── 모서리 찍기: 화면 점 → 3D ───────────────────────────────
    /** [x],[y]: 화면 비율(0~1, 왼쪽 위 원점). 결과 {position:[x,y,z], kind:'floor'|'wall'|'depth'} 또는 null. */
    fun requestHit(x: Float, y: Float, result: MethodChannel.Result) {
        if (!pendingHit.compareAndSet(null, HitRequest(x, y, result))) {
            result.error("BUSY", "이전 요청을 처리 중입니다", null)
        }
    }

    private fun handleHit(frame: Frame, camera: Camera) {
        val req = pendingHit.getAndSet(null) ?: return
        if (camera.trackingState != TrackingState.TRACKING) {
            reply { req.result.success(null) }
            return
        }
        // 화면 비율 → 뷰 픽셀. 평면(바닥·벽) 맞은 것을 먼저, 없으면 깊이 점.
        val px = req.x * viewWidth
        val py = req.y * viewHeight
        var best: Map<String, Any?>? = null
        try {
            for (hit in frame.hitTest(px, py)) {
                val tr = hit.trackable
                val pose = hit.hitPose
                val pos = listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble())
                val kind = when {
                    tr is Plane && tr.isPoseInPolygon(pose) ->
                        if (tr.type == Plane.Type.VERTICAL) "wall" else "floor"
                    tr is DepthPoint -> "depth"
                    else -> continue
                }
                best = mapOf("position" to pos, "kind" to kind, "distance" to hit.distance.toDouble())
                if (kind != "depth") break
            }
        } catch (e: Exception) {
            best = null
        }
        val out = best
        reply { req.result.success(out) }
    }

    // ── 칠하기 설정 ───────────────────────────────────────────
    /** [mode]: SurfacePaint.MODE_*. [colors]: ARGB — 안 찍힘, 1장, 인식 중. */
    fun setPaint(mode: Int, colors: List<Int>?) {
        surfaceView.queueEvent {
            paint.mode = mode
            colors?.forEachIndexed { i, c -> if (i < 3) paint.setColor(i, c) }
        }
    }

    /** 사용자가 찍은 모서리로 만든 벽(XZ 선분들)과 방 방향. 비우면 자동(깊이 기둥)으로 돌아간다. */
    fun setRoom(angle: Float, walls: List<FloatArray>) {
        surfaceView.queueEvent { paint.setManualWalls(angle, walls) }
    }

    // ── 촬영 ─────────────────────────────────────────────────
    fun requestCapture(path: String, burst: Int, result: MethodChannel.Result) {
        val request = CaptureRequest(path, result, burst.coerceIn(1, 5))
        if (!pendingCapture.compareAndSet(null, request)) {
            result.error("BUSY", "이전 촬영을 처리 중입니다", null)
        }
    }

    /**
     * 연속 [CaptureRequest.burst]개 프레임을 모아 가장 선명한 1장만 저장한다.
     * 사용자가 멈춘 순간(Dart가 판정)에 요청되므로 연속 프레임은 거의 같은 시점이고,
     * 손떨림·노이즈 차이만 있다 — 그중 최선을 고른다.
     */
    private fun handleCapture(frame: Frame, camera: Camera) {
        val burst = collecting
            ?: pendingCapture.getAndSet(null)?.let { Burst(it) }?.also { collecting = it }
            ?: return
        if (camera.trackingState != TrackingState.TRACKING) {
            if (burst.candidates.isEmpty()) {
                collecting = null
                reply { burst.request.result.error("NOT_TRACKING", "트래킹 중이 아닙니다", null) }
            } else {
                finishBurst(burst)
            }
            return
        }
        val yuv: YuvFrame = try {
            val image = frame.acquireCameraImage()
            try {
                grabber.copyYuv(image)
            } finally {
                image.close()
            }
        } catch (e: Exception) {
            // 이미지가 아직 없으면 다음 프레임에서 다시. 계속 없으면 모은 것으로 끝낸다.
            burst.misses += 1
            if (burst.misses >= 10) {
                if (burst.candidates.isEmpty()) {
                    collecting = null
                    reply { burst.request.result.error("NO_IMAGE", e.message, null) }
                } else {
                    finishBurst(burst)
                }
            }
            return
        }

        val intrinsics = camera.imageIntrinsics
        val focal = intrinsics.focalLength
        val principal = intrinsics.principalPoint
        val pose = camera.pose
        val q = FloatArray(4)
        pose.getRotationQuaternion(q, 0)
        val camToWorld = FloatArray(16)
        pose.toMatrix(camToWorld, 0)
        @Suppress("DEPRECATION")
        val displayRotation = activity.windowManager.defaultDisplay.rotation
        burst.candidates.add(
            Candidate(
                yuv = yuv,
                fx = focal[0].toDouble(),
                fy = focal[1].toDouble(),
                cx = principal[0].toDouble(),
                cy = principal[1].toDouble(),
                position = listOf(pose.tx().toDouble(), pose.ty().toDouble(), pose.tz().toDouble()),
                rotation = q.map { it.toDouble() },
                timestampNs = frame.timestamp,
                segment = segment,
                camToWorld = camToWorld,
                depth = lastDepth,
                exifOrientation = FrameGrabber.exifOrientationFor(sensorOrientation, displayRotation),
            ),
        )
        if (burst.candidates.size >= burst.request.burst) finishBurst(burst)
    }

    private fun finishBurst(burst: Burst) {
        collecting = null
        val req = burst.request
        val candidates = burst.candidates.toList()
        try {
            io.execute {
                try {
                    val scores = candidates.map { grabber.sharpness(it.yuv) }
                    val bestIndex = scores.indices.maxByOrNull { scores[it] } ?: 0
                    val best = candidates[bestIndex]
                    grabber.writeJpeg(best.yuv, req.path, 92, best.exifOrientation)
                    val paintView = SurfacePaint.View(
                        best.camToWorld,
                        best.fx.toFloat(), best.fy.toFloat(), best.cx.toFloat(), best.cy.toFloat(),
                        best.yuv.width, best.yuv.height, best.depth,
                    )
                    surfaceView.queueEvent {
                        if (best.segment == segment) paint.addView(paintView)
                    }
                    val map = mapOf(
                        "path" to req.path,
                        "width" to best.yuv.width,
                        "height" to best.yuv.height,
                        "fx" to best.fx,
                        "fy" to best.fy,
                        "cx" to best.cx,
                        "cy" to best.cy,
                        "position" to best.position,
                        "rotation" to best.rotation,
                        "sharpness" to scores[bestIndex],
                        "burstSharpness" to scores,
                        "timestampNs" to best.timestampNs,
                        "segment" to best.segment,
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
