package com.gecko.scan.arcapture

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * 공간에 붙는 촬영 칠하기(1차: 바닥·벽 평면).
 * 인식된 평면을 10cm 칸으로 나누고, 칸마다 '각도가 다른 사진 몇 장에 찍혔나'를 센다.
 * 0 = 빨강(안 찍힘), 1 = 노랑, 2+ = 지움. 매 프레임 GL로 그리므로 화면이 움직여도 벽에 붙어 있다.
 * 설계: docs/superpowers/specs/2026-09-28-anchored-paint-design.md
 *
 * 안드로이드 의존 없음(단위 테스트). GL 스레드에서만 쓴다.
 * 행렬은 모두 열 우선 4×4, camera→world(ARCore Pose.toMatrix). 카메라는 GL 규약(+y 위, −z 전방).
 */
class SurfacePaint(
    val cell: Float = 0.1f,
    val maxCells: Int = 12000,
    val maxSurfels: Int = 14000,
) {
    companion object {
        const val FLOOR = 0
        const val WALL = 1

        const val MODE_OFF = 0
        const val MODE_SCAN = 1
        const val MODE_COVERAGE = 2

        const val FLOATS_PER_VERTEX = 9 // xyz + rgba + 타일 안 좌표 uv(격자선)
        const val FLOATS_PER_CELL = FLOATS_PER_VERTEX * 6

        private const val MIN_DISTANCE = 0.2f
        private const val MAX_DISTANCE = 5f
        // 실제로 자리를 옮겨야(2m 앞 벽 기준 약 50cm) 다른 각도로 인정 — 같은 자리 사진으로는 안 지워진다
        private const val MIN_ANGLE_COS = 0.96593f // cos 15°
        private const val GRAZING_COS = 0.17f // 80°보다 비스듬하면 안 찍힌 것으로
        private const val CAP = 3
        private const val MIN_FLOOR_AREA = 0.3f
        private const val MIN_PLANE_AREA = 0.1f
        private const val WALL_ANGLE_STEP = (Math.PI / 18).toFloat() // 10°
        private const val OFFSET_BUCKET = 0.25f
        private const val WALL_HEIGHT = 2.2f
        private const val WALL_HEIGHT_MAX = 2.6f
        private const val MIN_WALL_WIDTH_FOR_EXTEND = 0.4f
        private const val SURFACE_LIFT = 0.01f
        private const val TILE_INSET = 0.86f

        // 표면 타일: 깊이 센서로 본 모든 표면(흰 벽·바닥 구석·가구)을 방 방향에 맞춘 10cm 바둑판으로 칠한다.
        private const val SURFEL_MIN_DEPTH = 0.3f
        private const val SURFEL_MAX_DEPTH = 3.5f // 멀수록 깊이 오차가 커서 칠하지 않는다
        /** 울퉁불퉁한 표면(이불·옷 더미) 제외: 십자 이웃과 대각 이웃으로 구한 두 법선이 이보다 다르면 건너뜀 */
        private const val ROUGH_COS = 0.94f // 약 20°
        // 방의 뼈대(바닥·벽)만 칠한다 — 가구·옷 더미·천장은 칠하지 않는다
        /** 바닥: 인식된 바닥 높이에서 이만큼 안의 위를 향한 표면 */
        private const val FLOOR_BAND = 0.1f
        /** 벽 줄: 같은 줄에서 이만큼 안쪽 깊이는 같은 벽(오차로 두 겹이 되지 않게), 더 떨어지면 다른 면 */
        private const val WALL_MERGE = 0.2f
        /** 벽 판정(높이 기둥): 바닥에서 이 높이까지 올라가고 */
        private const val WALL_TOP_MIN = 1.5f
        /** 위아래로 이만큼 이어진 세로 표면 줄만 벽 */
        private const val WALL_SPAN_MIN = 0.8f
        /** 잡음 제거: 서로 다른 깊이 프레임에서 이 횟수 이상 본 면만 그린다 */
        private const val FACE_MIN_HITS = 2
        /** 방 방향이 이보다 많이 바뀌면(촬영 전) 바둑판을 다시 깐다 */
        private const val ANGLE_RESET_RAD = 0.052f // 3°
        private const val MIN_WALL_HEIGHT_FOR_ANGLE = 0.8f
        const val AXIS_S = 0
        const val AXIS_Y = 1
        const val AXIS_T = 2
    }

    /** ARCore 평면 1개. polygon은 월드 xyz를 이어 붙인 배열. */
    class PlaneInput(
        val kind: Int,
        val center: FloatArray,
        val normal: FloatArray,
        val polygon: FloatArray,
    )

    /** 깊이 격자(칸 단위 intrinsics, m). 0 = 측정 없음. */
    class DepthSample(
        val camToWorld: FloatArray,
        val cols: Int,
        val rows: Int,
        val depth: FloatArray,
        val fx: Float,
        val fy: Float,
        val cx: Float,
        val cy: Float,
    )

    /** 저장된 사진 1장(CPU 이미지 픽셀 기준 intrinsics) + 찍을 때의 깊이(가림 검사). */
    class View(
        val camToWorld: FloatArray,
        val fx: Float,
        val fy: Float,
        val cx: Float,
        val cy: Float,
        val width: Int,
        val height: Int,
        val depth: DepthSample?,
    )

    /** 벽 한 줄(세로 10cm 띠): 같은 벽이면 깊이를 하나로(평균) 묶고, 본 높이 범위로 벽인지 판정 */
    class WallColumn(var meanD: Float) {
        var n = 0
        var minY = Float.MAX_VALUE
        var maxY = -Float.MAX_VALUE
        /** 사용자가 찍은 벽: 깊이는 고정, 높이 조건 없음 */
        var manual = false
        fun add(d: Float, y: Float) {
            n++
            meanD += (d - meanD) / n
            addHeight(y)
        }
        fun addHeight(y: Float) {
            if (y < minY) minY = y
            if (y > maxY) maxY = y
        }
    }

    class Cell(val key: Long) {
        val center = FloatArray(3)
        val normal = FloatArray(3)
        val axisU = FloatArray(3)
        val axisV = FloatArray(3)

        /** 평면 테두리 밖(벽을 바닥·천장 쪽으로 늘린 칸) — 깊이가 맞을 때만 보인다. */
        var extended = false

        /** 깊이로 본 표시 여부: 앞에 물건이 있으면 숨김, 늘린 칸은 실제 표면이 있을 때만. */
        var visible = true

        /** 늘린 칸이 한 번이라도 실제 표면으로 확인됐는지(채움 % 분모). */
        var confirmed = true

        /** 깊이로 만든 표면 타일 */
        var surfel = false

        /** 표면 타일: 본 프레임 수, 면 축·방향, 바둑판 칸, 벽이면 속한 벽 줄 */
        var hits = 0
        var faceAxis = AXIS_Y
        var faceSign = 1
        var ga = 0
        var gb = 0
        var wall: WallColumn? = null
        val dirs = ArrayList<FloatArray>(CAP)
        val level get() = min(2, dirs.size)

        /** 평면 테두리 안으로 확인된 칸: 늘린 칸이었다면 바로 보이게. */
        fun markInside() {
            if (!extended) return
            extended = false
            confirmed = true
            visible = true
        }
    }

    var mode = MODE_OFF
        set(value) {
            if (field != value) dirty = true
            field = value
        }

    /** 단계별 색(rgba 0~1): 0 = 안 찍힘, 1 = 1장, 2 = 인식 중(공간 인식 단계). */
    private val colors = arrayOf(
        floatArrayOf(0.86f, 0.15f, 0.15f, 0.4f),
        floatArrayOf(0.85f, 0.47f, 0.02f, 0.35f),
        floatArrayOf(0.23f, 0.36f, 1f, 0.28f),
    )

    fun setColor(index: Int, argb: Int) {
        colors[index] = floatArrayOf(
            ((argb shr 16) and 0xFF) / 255f,
            ((argb shr 8) and 0xFF) / 255f,
            (argb and 0xFF) / 255f,
            ((argb ushr 24) and 0xFF) / 255f,
        )
        dirty = true
    }

    private val cache = HashMap<Long, Cell>()
    private val active = ArrayList<Cell>()

    /** 표면 타일: 면 키(축·방향·벽 줄 번호·바둑판 칸) → 칸. 한 칸의 한 면에는 타일이 하나뿐이라 겹치지 않는다. */
    private val surfels = HashMap<Long, Cell>()

    /** 벽 줄: (축, 방향, 가로 칸) → 깊이가 다른 면들(보통 1개) */
    private val wallColumns = HashMap<Long, ArrayList<WallColumn>>()

    /** false 면 ARCore 평면 타일을 그리지 않는다(깊이 지원 기기: 표면 타일만으로 바둑판을 맞춘다). */
    var usePlaneTiles = true
        set(value) {
            if (field != value) dirty = true
            field = value
            if (!value) active.clear()
        }

    /** 방 방향(라디안): 바둑판 s 축 = (cos, 0, sin). 벽 평면 법선의 4배각 원형 평균(또는 사용자가 찍은 모서리). */
    var roomAngle = 0f
        private set

    /** 사용자가 찍은 모서리로 만든 벽: 방 좌표 (축, 오프셋, 범위 lo~hi). 있으면 깊이 기둥 대신 이 벽에 붙인다. */
    private class ManualWall(val axis: Int, val offset: Float, val lo: Float, val hi: Float)
    private val manualWalls = ArrayList<ManualWall>()
    val hasManualWalls get() = manualWalls.isNotEmpty()

    /** 모서리로 만든 벽(월드 XZ 선분 [x0,z0,x1,z1])과 방 방향을 받는다. 비면 자동으로 돌아간다. */
    fun setManualWalls(angle: Float, walls: List<FloatArray>) {
        manualWalls.clear()
        if (walls.isNotEmpty()) roomAngle = angle
        val ca = cos(roomAngle)
        val sa = sin(roomAngle)
        for (w in walls) {
            val s0 = w[0] * ca + w[1] * sa
            val t0 = -w[0] * sa + w[1] * ca
            val s1 = w[2] * ca + w[3] * sa
            val t1 = -w[2] * sa + w[3] * ca
            // 방 방향에 맞춰 s 또는 t 가 거의 같은 선분만(사각형에 가까운 방). 기울어진 벽은 긴 쪽 축으로
            if (abs(s1 - s0) <= abs(t1 - t0)) {
                manualWalls.add(ManualWall(AXIS_S, (s0 + s1) / 2, min(t0, t1) - 0.1f, max(t0, t1) + 0.1f))
            } else {
                manualWalls.add(ManualWall(AXIS_T, (t0 + t1) / 2, min(s0, s1) - 0.1f, max(s0, s1) + 0.1f))
            }
        }
        surfels.clear()
        wallColumns.clear()
        dirty = true
    }

    /** 세로 면 점(방 좌표)이 모서리로 만든 벽 가까이(20cm)면 그 벽, 아니면 null */
    private fun manualWallFor(axis: Int, d: Float, along: Float): ManualWall? {
        for (w in manualWalls) {
            if (w.axis == axis && abs(w.offset - d) < 0.2f && along >= w.lo && along <= w.hi) return w
        }
        return null
    }

    /** 정점 버퍼에 필요한 최대 칸 수 */
    val capacity get() = maxCells + maxSurfels
    val surfelCount get() = surfels.size
    private val views = ArrayList<View>()

    /** 그릴 칸이 바뀌었으면 true — 정점 버퍼를 다시 만든다. */
    var dirty = true
        private set

    var floorY: Float? = null
        private set

    val activeCells: List<Cell> get() = active
    val viewCount get() = views.size

    fun clear() {
        cache.clear()
        active.clear()
        surfels.clear()
        wallColumns.clear()
        views.clear()
        roomAngle = 0f
        floorY = null
        dirty = true
    }

    // ── 평면 → 칸 ─────────────────────────────────────────────
    fun updatePlanes(planes: List<PlaneInput>) {
        floorY = planes
            .filter { it.kind == FLOOR && horizontalArea(it.polygon) >= MIN_FLOOR_AREA }
            .minOfOrNull { it.center[1] }
        updateRoomAngle(planes)
        val seen = HashSet<Long>()
        active.clear()
        if (usePlaneTiles) {
            for (p in planes) {
                if (active.size >= maxCells) break
                when (p.kind) {
                    FLOOR -> addFloorCells(p, seen)
                    WALL -> addWallCells(p, seen)
                }
            }
        }
        if (cache.size > maxCells * 3) cache.keys.retainAll(seen)
        dirty = true
    }

    /** 키 1m 가까운 벽 평면들의 방향으로 방 방향을 정한다. 사진을 찍기 전에만 바꾼다(바꾸면 바둑판을 새로 깐다). */
    private fun updateRoomAngle(planes: List<PlaneInput>) {
        if (views.isNotEmpty() || manualWalls.isNotEmpty()) return
        var sx = 0f
        var sy = 0f
        var n = 0
        for (p in planes) {
            if (p.kind != WALL) continue
            val ys = (0 until p.polygon.size / 3).map { p.polygon[it * 3 + 1] }
            if (ys.isEmpty() || ys.max() - ys.min() < MIN_WALL_HEIGHT_FOR_ANGLE) continue
            val nx = p.normal[0]
            val nz = p.normal[2]
            if (nx * nx + nz * nz < 1e-6f) continue
            val a = atan2(nz, nx) * 4
            sx += cos(a)
            sy += sin(a)
            n++
        }
        if (n == 0) return
        val angle = atan2(sy, sx) / 4
        var diff = abs(angle - roomAngle) % (Math.PI.toFloat() / 2)
        if (diff > Math.PI.toFloat() / 4) diff = Math.PI.toFloat() / 2 - diff
        if (diff > ANGLE_RESET_RAD) {
            roomAngle = angle
            surfels.clear()
            wallColumns.clear()
            dirty = true
        }
    }

    /** 방 좌표(s, y, t) ↔ 월드. s = (cos, 0, sin), t = (−sin, 0, cos) */
    private fun axisWorld(axis: Int): FloatArray {
        val c = cos(roomAngle)
        val s = sin(roomAngle)
        return when (axis) {
            AXIS_S -> floatArrayOf(c, 0f, s)
            AXIS_T -> floatArrayOf(-s, 0f, c)
            else -> floatArrayOf(0f, 1f, 0f)
        }
    }

    // ── 깊이 → 표면 타일(방 방향 바둑판) ─────────────────────
    /**
     * 깊이 격자의 월드 점들(cols×rows, 없으면 NaN)로 표면 타일을 쌓는다.
     * 이웃 점으로 법선을 구해(카메라 쪽) 방 좌표에서 가장 가까운 축(바닥·천장 / 두 벽 방향)의 면으로 맞추고,
     * 면 안의 위치는 10cm 바둑판 칸으로, 면까지 거리는 본 값의 평균으로 둔다.
     * 같은 면·칸은 한 프레임에 한 번만 센다. [FACE_MIN_HITS] 번 이상 본 면만 그린다(센서 잡음 제거).
     * @return 이번에 새로 보이게 된 타일 수
     */
    fun addSurfels(world: FloatArray, cols: Int, rows: Int, camPos: FloatArray): Int {
        var shown = 0
        var moved = false
        val frameSeen = HashSet<Long>()
        val ca = cos(roomAngle)
        val sa = sin(roomAngle)
        for (r in 1 until rows - 1) {
            for (c in 1 until cols - 1) {
                val i = r * cols + c
                val l = i - 1
                val rt = i + 1
                val up = i - cols
                val dn = i + cols
                if (!valid(world, i) || !valid(world, l) || !valid(world, rt) ||
                    !valid(world, up) || !valid(world, dn)
                ) continue
                val px = world[i * 3]
                val py = world[i * 3 + 1]
                val pz = world[i * 3 + 2]
                val dx = px - camPos[0]
                val dy = py - camPos[1]
                val dz = pz - camPos[2]
                val depth = sqrt(dx * dx + dy * dy + dz * dz)
                if (depth < SURFEL_MIN_DEPTH || depth > SURFEL_MAX_DEPTH) continue
                val ux = world[rt * 3] - world[l * 3]
                val uy = world[rt * 3 + 1] - world[l * 3 + 1]
                val uz = world[rt * 3 + 2] - world[l * 3 + 2]
                val vx = world[dn * 3] - world[up * 3]
                val vy = world[dn * 3 + 1] - world[up * 3 + 1]
                val vz = world[dn * 3 + 2] - world[up * 3 + 2]
                val lu = sqrt(ux * ux + uy * uy + uz * uz)
                val lv = sqrt(vx * vx + vy * vy + vz * vz)
                // 이웃 두 칸 사이가 너무 멀면 물체 경계(깊이 끊김)
                if (lu > depth * 0.3f || lv > depth * 0.3f || lu < 1e-4f || lv < 1e-4f) continue
                var nx = uy * vz - uz * vy
                var ny = uz * vx - ux * vz
                var nz = ux * vy - uy * vx
                val ln = sqrt(nx * nx + ny * ny + nz * nz)
                if (ln < 1e-8f) continue
                nx /= ln
                ny /= ln
                nz /= ln
                // 평평한지: 대각 이웃(↖↘, ↗↙)으로 구한 법선이 십자 이웃 법선과 비슷해야 한다
                val ul = up - 1
                val dr = dn + 1
                val ur = up + 1
                val dl = dn - 1
                if (!valid(world, ul) || !valid(world, dr) || !valid(world, ur) || !valid(world, dl)) continue
                val ax = world[dr * 3] - world[ul * 3]
                val ay = world[dr * 3 + 1] - world[ul * 3 + 1]
                val az = world[dr * 3 + 2] - world[ul * 3 + 2]
                val bx = world[dl * 3] - world[ur * 3]
                val by = world[dl * 3 + 1] - world[ur * 3 + 1]
                val bz = world[dl * 3 + 2] - world[ur * 3 + 2]
                val mx = ay * bz - az * by
                val my = az * bx - ax * bz
                val mz = ax * by - ay * bx
                val lm = sqrt(mx * mx + my * my + mz * mz)
                if (lm < 1e-8f || abs(nx * mx + ny * my + nz * mz) / lm < ROUGH_COS) continue
                if (nx * dx + ny * dy + nz * dz > 0) { // 카메라 쪽을 보게
                    nx = -nx
                    ny = -ny
                    nz = -nz
                }
                // 방 좌표
                val ps = px * ca + pz * sa
                val pt = -px * sa + pz * ca
                val ns = nx * ca + nz * sa
                val nt = -nx * sa + nz * ca
                val axis = when {
                    abs(ny) >= abs(ns) && abs(ny) >= abs(nt) -> AXIS_Y
                    abs(ns) >= abs(nt) -> AXIS_S
                    else -> AXIS_T
                }
                val sign = when (axis) {
                    AXIS_Y -> if (ny >= 0) 1 else -1
                    AXIS_S -> if (ns >= 0) 1 else -1
                    else -> if (nt >= 0) 1 else -1
                }
                // 바닥(위를 향함, 바닥 높이 ±10cm) 또는 벽(세로)만. 천장·가구 윗면은 건너뛴다.
                val fy = floorY ?: continue
                val a: Int
                val b: Int
                var col: WallColumn? = null
                var colIdx = 0
                when (axis) {
                    AXIS_Y -> {
                        if (sign < 0 || abs(py - fy) > FLOOR_BAND) continue
                        a = floor(ps / cell).toInt()
                        b = floor(pt / cell).toInt()
                    }
                    else -> {
                        val d = if (axis == AXIS_S) ps else pt
                        a = floor((if (axis == AXIS_S) pt else ps) / cell).toInt()
                        b = floor(py / cell).toInt()
                        if (py < fy - 0.05f) continue
                        val list = wallColumns.getOrPut(faceKey(axis, sign, 0, a, 0)) { ArrayList(1) }
                        val mw = if (manualWalls.isEmpty()) null
                        else manualWallFor(axis, d, if (axis == AXIS_S) pt else ps) ?: continue // 찍은 벽 밖 세로 면은 안 칠함
                        if (mw != null) {
                            // 찍은 벽 평면에 정확히 붙인다(깊이 오차 무시)
                            if (list.isEmpty()) list.add(WallColumn(mw.offset).also { it.manual = true })
                            colIdx = 0
                            col = list[0]
                            col.addHeight(py)
                        } else {
                            // 같은 벽 줄에서 20cm 안의 면에 합친다(없으면 새 면)
                            colIdx = list.indexOfFirst { abs(it.meanD - d) < WALL_MERGE }
                            if (colIdx < 0) {
                                list.add(WallColumn(d))
                                colIdx = list.size - 1
                            }
                            col = list[colIdx]
                            col.add(d, py)
                        }
                    }
                }
                val fk = faceKey(axis, sign, colIdx, a, b)
                if (!frameSeen.add(fk)) continue
                val f = surfels.getOrPut(fk) {
                    newFace(fk, axis, sign).also {
                        it.ga = a
                        it.gb = b
                        it.wall = col
                    }
                }
                f.hits++
                placeFace(f)
                if (f.hits > FACE_MIN_HITS) moved = true
                if (f.hits == FACE_MIN_HITS) {
                    pendingRecount.add(f)
                    shown++
                }
                if (surfels.size >= maxSurfels) break
            }
            if (surfels.size >= maxSurfels) break
        }
        if (shown > 0 || moved) dirty = true
        return shown
    }

    private fun newFace(key: Long, axis: Int, sign: Int): Cell = Cell(key).apply {
        surfel = true
        faceAxis = axis
        faceSign = sign
        extended = false
        confirmed = true
        visible = true
        val n = axisWorld(axis)
        normal.set(n[0] * sign, n[1] * sign, n[2] * sign)
        val half = cell / 2 // 테두리 선이 이어져 바둑판이 되도록 칸을 꽉 채운다
        val (uAxis, vAxis) = when (axis) {
            AXIS_Y -> AXIS_S to AXIS_T
            AXIS_S -> AXIS_T to AXIS_Y
            else -> AXIS_S to AXIS_Y
        }
        val u = axisWorld(uAxis)
        val v = axisWorld(vAxis)
        axisU.set(u[0] * half, u[1] * half, u[2] * half)
        axisV.set(v[0] * half, v[1] * half, v[2] * half)
    }

    /** 타일 중심: 면 안은 바둑판 칸 가운데, 바닥은 바닥 높이, 벽은 그 벽 줄의 평균 깊이(한 벽은 한 평면) */
    private fun placeFace(f: Cell) {
        val fy = floorY ?: return
        val d = when (f.faceAxis) {
            AXIS_Y -> fy
            else -> f.wall?.meanD ?: return
        } + f.faceSign * SURFACE_LIFT
        val ca = (f.ga + 0.5f) * cell
        val cb = (f.gb + 0.5f) * cell
        val (s, y, tt) = when (f.faceAxis) {
            AXIS_Y -> Triple(ca, d, cb)
            AXIS_S -> Triple(d, cb, ca)
            else -> Triple(ca, cb, d)
        }
        val c = cos(roomAngle)
        val sn = sin(roomAngle)
        f.center.set(s * c - tt * sn, y, s * sn + tt * c)
    }

    /** 벽 줄이 벽만큼 키가 큰지(바닥 근처부터 1.5m+, 0.8m 이상 이어짐) — 의자·건조대·옷 더미 제외 */
    private fun isTallWall(col: WallColumn?): Boolean {
        val fy = floorY ?: return false
        col ?: return false
        if (col.manual) return true
        return col.maxY - fy >= WALL_TOP_MIN && col.maxY - col.minY >= WALL_SPAN_MIN
    }

    private fun faceKey(axis: Int, sign: Int, layer: Int, a: Int, b: Int): Long =
        ((axis.toLong() and 0x3L) shl 61) or
            ((if (sign > 0) 1L else 0L) shl 60) or
            ((layer.toLong() and 0xFFFL) shl 48) or
            ((a.toLong() and 0xFFFFFFL) shl 24) or
            (b.toLong() and 0xFFFFFFL)

    /** 그릴 표면 타일(충분히 본 것) */
    private fun drawableSurfels(): Sequence<Cell> =
        surfels.values.asSequence().filter {
            it.hits >= FACE_MIN_HITS && (it.faceAxis == AXIS_Y || isTallWall(it.wall))
        }

    private fun valid(w: FloatArray, i: Int) = !w[i * 3].isNaN()

    private fun addFloorCells(p: PlaneInput, seen: HashSet<Long>) {
        val poly = p.polygon
        val n = poly.size / 3
        if (n < 3 || horizontalArea(poly) < MIN_PLANE_AREA) return
        val xs = FloatArray(n) { poly[it * 3] }
        val zs = FloatArray(n) { poly[it * 3 + 2] }
        val iy = (p.center[1] / OFFSET_BUCKET).roundToInt()
        val y = p.center[1] + SURFACE_LIFT
        val half = cell / 2 * TILE_INSET
        for (ix in floor(xs.min() / cell).toInt()..floor(xs.max() / cell).toInt()) {
            for (iz in floor(zs.min() / cell).toInt()..floor(zs.max() / cell).toInt()) {
                if (active.size >= maxCells) return
                val x = (ix + 0.5f) * cell
                val z = (iz + 0.5f) * cell
                if (!insidePolygon(x, z, xs, zs)) continue
                val key = key(FLOOR, iy, ix, iz)
                if (!seen.add(key)) continue
                val c = cellFor(key, x, y, z)
                c.normal.set(0f, 1f, 0f)
                c.axisU.set(half, 0f, 0f)
                c.axisV.set(0f, 0f, half)
                c.markInside()
                active.add(c)
            }
        }
    }

    private fun addWallCells(p: PlaneInput, seen: HashSet<Long>) {
        val poly = p.polygon
        val n = poly.size / 3
        if (n < 3) return
        val nx = p.normal[0]
        val nz = p.normal[2]
        if (nx * nx + nz * nz < 1e-6f) return
        // 법선 각도를 10° 단위로 맞춘 벽 좌표계: s = 벽 따라, t = 높이(월드 y)
        val ai = (atan2(nz, nx) / WALL_ANGLE_STEP).roundToInt()
        val a = ai * WALL_ANGLE_STEP
        val nbx = cos(a)
        val nbz = sin(a)
        val ubx = -nbz
        val ubz = nbx
        val d = p.center[0] * nbx + p.center[2] * nbz
        val di = (d / OFFSET_BUCKET).roundToInt()
        val ss = FloatArray(n) { poly[it * 3] * ubx + poly[it * 3 + 2] * ubz }
        val ts = FloatArray(n) { poly[it * 3 + 1] }
        val sMin = ss.min()
        val sMax = ss.max()
        var tLo = ts.min()
        var tHi = ts.max()
        if ((sMax - sMin) * (tHi - tLo) < MIN_PLANE_AREA) return
        val fy = floorY
        val extend = fy != null && sMax - sMin >= MIN_WALL_WIDTH_FOR_EXTEND
        if (extend && fy != null) {
            tLo = min(tLo, fy)
            tHi = max(tHi, min(fy + WALL_HEIGHT, fy + WALL_HEIGHT_MAX))
        }
        val half = cell / 2 * TILE_INSET
        val lift = d + SURFACE_LIFT
        val ang = ((ai % 36) + 36) % 36
        for (si in floor(sMin / cell).toInt()..floor(sMax / cell).toInt()) {
            for (ti in floor(tLo / cell).toInt()..floor(tHi / cell).toInt()) {
                if (active.size >= maxCells) return
                val s = (si + 0.5f) * cell
                val t = (ti + 0.5f) * cell
                if (s < sMin || s > sMax) continue
                if (fy != null && t < fy) continue
                val inside = insidePolygon(s, t, ss, ts)
                if (!inside && !extend) continue
                val key = key(WALL + ang * 2, di, si, ti)
                if (!seen.add(key)) continue
                val c = cellFor(key, ubx * s + nbx * lift, t, ubz * s + nbz * lift)
                c.normal.set(nbx, 0f, nbz)
                c.axisU.set(ubx * half, 0f, ubz * half)
                c.axisV.set(0f, half, 0f)
                // 새 칸은 '늘린 칸'(깊이로 확인될 때까지 숨김)으로 시작한다.
                if (inside) c.markInside()
                active.add(c)
            }
        }
    }

    /** 캐시에서 칸을 찾거나 새로 만든다. 새 칸은 지금까지 찍은 사진으로 센다. */
    private fun cellFor(key: Long, x: Float, y: Float, z: Float): Cell {
        val existing = cache[key]
        val c = existing ?: Cell(key).also {
            it.extended = true
            it.confirmed = false
            it.visible = false
            cache[key] = it
        }
        c.center.set(x, y, z)
        // 법선은 호출자가 채우므로 세기는 그리기 직전(flushRecount)에 한다.
        if (existing == null) pendingRecount.add(c)
        return c
    }

    private val pendingRecount = ArrayList<Cell>()

    /** updatePlanes 뒤: 새 칸을 지금까지 찍은 사진으로 센다. */
    private fun flushRecount() {
        for (c in pendingRecount) {
            c.dirs.clear()
            for (v in views) {
                if (c.dirs.size >= CAP) break
                addDirection(c, v)
            }
        }
        pendingRecount.clear()
    }

    // ── 사진 → 칸 세기 ─────────────────────────────────────────
    fun addView(v: View) {
        views.add(v)
        for (c in cache.values) {
            if (c.dirs.size < CAP) addDirection(c, v)
        }
        for (c in drawableSurfels()) {
            if (c.dirs.size < CAP) addDirection(c, v)
        }
        dirty = true
    }

    private fun addDirection(c: Cell, v: View) {
        val dir = seenDirection(v, c.center, c.normal) ?: return
        for (o in c.dirs) {
            if (o[0] * dir[0] + o[1] * dir[1] + o[2] * dir[2] >= MIN_ANGLE_COS) return
        }
        c.dirs.add(dir)
    }

    /** [v] 사진에 [p]가 찍혔으면 카메라→점 단위 방향, 아니면 null. */
    fun seenDirection(v: View, p: FloatArray, normal: FloatArray?): FloatArray? {
        val m = v.camToWorld
        val rx = p[0] - m[12]
        val ry = p[1] - m[13]
        val rz = p[2] - m[14]
        val x = m[0] * rx + m[1] * ry + m[2] * rz
        val y = m[4] * rx + m[5] * ry + m[6] * rz
        val z = -(m[8] * rx + m[9] * ry + m[10] * rz)
        if (z < MIN_DISTANCE || z > MAX_DISTANCE) return null
        val u = v.fx * x / z + v.cx
        val vv = v.cy - v.fy * y / z
        if (u < 0 || vv < 0 || u >= v.width || vv >= v.height) return null
        val len = sqrt(rx * rx + ry * ry + rz * rz)
        val dx = rx / len
        val dy = ry / len
        val dz = rz / len
        if (normal != null && abs(dx * normal[0] + dy * normal[1] + dz * normal[2]) < GRAZING_COS) return null
        val grid = v.depth
        if (grid != null) {
            val d = sampleDepth(grid, p)
            if (d != null && d.second > 0 && d.first > d.second * 1.1f + 0.05f) return null
        }
        return floatArrayOf(dx, dy, dz)
    }

    /** 점 [p]를 깊이 격자에 투영 → (점까지 깊이, 그 방향에서 잰 깊이). 격자 밖이면 null. */
    fun sampleDepth(g: DepthSample, p: FloatArray): Pair<Float, Float>? {
        val m = g.camToWorld
        val rx = p[0] - m[12]
        val ry = p[1] - m[13]
        val rz = p[2] - m[14]
        val x = m[0] * rx + m[1] * ry + m[2] * rz
        val y = m[4] * rx + m[5] * ry + m[6] * rz
        val z = -(m[8] * rx + m[9] * ry + m[10] * rz)
        if (z < 0.1f) return null
        val gu = g.fx * x / z + g.cx
        val gv = g.cy - g.fy * y / z
        if (gu < 0 || gv < 0 || gu >= g.cols || gv >= g.rows) return null
        return z to g.depth[gv.toInt() * g.cols + gu.toInt()]
    }

    // ── 깊이 → 보이기 ─────────────────────────────────────────
    /**
     * 새 깊이 격자(약 5Hz)로 칸 표시 여부를 갱신한다.
     * - 칸보다 확실히 가까운 표면(물건)이 있으면 숨긴다.
     * - 늘린 칸은 그 자리에 실제 표면이 있을 때만 보인다(허공에 뜨지 않게).
     * 격자 밖이거나 측정이 없으면 이전 상태를 유지한다.
     */
    fun updateVisibility(g: DepthSample) {
        for (c in active.asSequence() + drawableSurfels()) {
            val s = sampleDepth(g, c.center) ?: continue
            val z = s.first
            val d = s.second
            if (d <= 0f) continue
            val next = if (c.extended) {
                abs(z - d) <= d * 0.1f + 0.1f
            } else {
                z <= d * 1.1f + 0.1f
            }
            if (c.extended && next) c.confirmed = true
            if (next != c.visible) {
                c.visible = next
                dirty = true
            }
        }
    }

    // ── 그리기 ────────────────────────────────────────────────
    /** 정점(xyz rgba, 삼각형 2개/칸)을 [out]에 채우고 정점 수를 돌려준다. */
    fun buildVertices(out: FloatArray): Int {
        flushRecount()
        for (c in surfels.values) if (c.wall != null) placeFace(c)
        dirty = false
        if (mode == MODE_OFF) return 0
        var o = 0
        for (c in active.asSequence() + drawableSurfels()) {
            if (!c.visible) continue
            val color = if (mode == MODE_SCAN) colors[2] else when (c.level) {
                0 -> colors[0]
                1 -> colors[1]
                else -> continue
            }
            if (o + FLOATS_PER_CELL > out.size) break
            o = putCorner(out, o, c, -1f, -1f, color)
            o = putCorner(out, o, c, 1f, -1f, color)
            o = putCorner(out, o, c, 1f, 1f, color)
            o = putCorner(out, o, c, -1f, -1f, color)
            o = putCorner(out, o, c, 1f, 1f, color)
            o = putCorner(out, o, c, -1f, 1f, color)
        }
        return o / FLOATS_PER_VERTEX
    }

    private fun putCorner(out: FloatArray, at: Int, c: Cell, su: Float, sv: Float, color: FloatArray): Int {
        var o = at
        for (k in 0..2) out[o++] = c.center[k] + c.axisU[k] * su + c.axisV[k] * sv
        for (k in 0..3) out[o++] = color[k]
        out[o++] = (su + 1f) / 2f
        out[o++] = (sv + 1f) / 2f
        return o
    }

    /** (전체 칸, 다각도 2장 이상 칸). 확인 안 된 늘린 칸은 뺀다. */
    fun stats(): Pair<Int, Int> {
        flushRecount()
        var total = 0
        var done = 0
        for (c in active.asSequence() + drawableSurfels()) {
            if (!c.confirmed) continue
            total++
            if (c.level >= 2) done++
        }
        return total to done
    }

    // ── 도구 ─────────────────────────────────────────────────
    private fun key(kind: Int, offset: Int, a: Int, b: Int): Long =
        ((kind.toLong() and 0xFFL) shl 56) or
            ((offset.toLong() and 0xFFFFL) shl 40) or
            ((a.toLong() and 0xFFFFFL) shl 20) or
            (b.toLong() and 0xFFFFFL)

    private fun horizontalArea(poly: FloatArray): Float {
        val n = poly.size / 3
        var a = 0f
        for (i in 0 until n) {
            val j = (i + 1) % n
            a += poly[i * 3] * poly[j * 3 + 2] - poly[j * 3] * poly[i * 3 + 2]
        }
        return abs(a) / 2
    }

    private fun insidePolygon(x: Float, y: Float, xs: FloatArray, ys: FloatArray): Boolean {
        var inside = false
        var j = xs.size - 1
        for (i in xs.indices) {
            if ((ys[i] > y) != (ys[j] > y) &&
                x < (xs[j] - xs[i]) * (y - ys[i]) / (ys[j] - ys[i]) + xs[i]
            ) inside = !inside
            j = i
        }
        return inside
    }

    private fun FloatArray.set(a: Float, b: Float, c: Float) {
        this[0] = a
        this[1] = b
        this[2] = c
    }
}
