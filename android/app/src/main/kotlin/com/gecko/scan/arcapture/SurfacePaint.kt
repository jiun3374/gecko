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

        const val FLOATS_PER_VERTEX = 7 // xyz + rgba
        const val FLOATS_PER_CELL = FLOATS_PER_VERTEX * 6

        private const val MIN_DISTANCE = 0.2f
        private const val MAX_DISTANCE = 5f
        // 팔로 한 뼘(12cm)만 옮겨도 2m 앞 벽이 다른 각도(3.4°)로 보이게 3°
        private const val MIN_ANGLE_COS = 0.99863f // cos 3°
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

        // 표면 조각(surfel): 깊이 센서로 본 모든 표면(흰 벽·바닥 구석·가구)을 10cm 칸으로 칠한다.
        private const val SURFEL_VOXEL = 0.1f
        private const val SURFEL_HALF = 0.055f
        private const val SURFEL_MIN_DEPTH = 0.3f
        private const val SURFEL_MAX_DEPTH = 4.5f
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

        /** 깊이로 만든 표면 조각(평면이 아닌 곳) */
        var surfel = false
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

    /** 표면 조각: 10cm 복셀 키 → 칸. 평면 칸이 있는 복셀은 그리지 않는다(겹침 방지). */
    private val surfels = HashMap<Long, Cell>()
    private val planeVoxels = HashSet<Long>()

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
        planeVoxels.clear()
        views.clear()
        floorY = null
        dirty = true
    }

    // ── 평면 → 칸 ─────────────────────────────────────────────
    fun updatePlanes(planes: List<PlaneInput>) {
        floorY = planes
            .filter { it.kind == FLOOR && horizontalArea(it.polygon) >= MIN_FLOOR_AREA }
            .minOfOrNull { it.center[1] }
        val seen = HashSet<Long>()
        active.clear()
        for (p in planes) {
            if (active.size >= maxCells) break
            when (p.kind) {
                FLOOR -> addFloorCells(p, seen)
                WALL -> addWallCells(p, seen)
            }
        }
        if (cache.size > maxCells * 3) cache.keys.retainAll(seen)
        planeVoxels.clear()
        for (c in active) planeVoxels.add(voxelKey(c.center[0], c.center[1], c.center[2]))
        dirty = true
    }

    // ── 깊이 → 표면 조각 ──────────────────────────────────────
    /**
     * 깊이 격자의 월드 점들(cols×rows, 없으면 NaN)로 표면 조각을 더한다.
     * 이웃 점으로 법선을 구하고(카메라 쪽으로), 깊이가 끊기는 곳(물체 경계)은 건너뛴다.
     * 이미 평면 칸이 있는 복셀은 건너뛴다.
     * @return 새로 만든 조각 수
     */
    fun addSurfels(world: FloatArray, cols: Int, rows: Int, camPos: FloatArray): Int {
        if (surfels.size >= maxSurfels) return 0
        var added = 0
        val p = FloatArray(3)
        loop@ for (r in 1 until rows - 1) {
            for (c in 1 until cols - 1) {
                if (surfels.size >= maxSurfels) break@loop
                val i = r * cols + c
                val l = i - 1
                val rt = i + 1
                val up = i - cols
                val dn = i + cols
                if (!valid(world, i) || !valid(world, l) || !valid(world, rt) ||
                    !valid(world, up) || !valid(world, dn)
                ) continue
                p.set(world[i * 3], world[i * 3 + 1], world[i * 3 + 2])
                val depth = dist(p, camPos)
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
                if (nx * (camPos[0] - p[0]) + ny * (camPos[1] - p[1]) + nz * (camPos[2] - p[2]) < 0) {
                    nx = -nx
                    ny = -ny
                    nz = -nz
                }
                val vk = voxelKey(p[0], p[1], p[2])
                if (surfels.containsKey(vk) || planeVoxels.contains(vk)) continue
                // 평면 칸 바로 앞뒤(5cm)도 평면으로 본다
                if (planeVoxels.contains(voxelKey(p[0] - nx * 0.05f, p[1] - ny * 0.05f, p[2] - nz * 0.05f)) ||
                    planeVoxels.contains(voxelKey(p[0] + nx * 0.05f, p[1] + ny * 0.05f, p[2] + nz * 0.05f))
                ) continue
                surfels[vk] = makeSurfel(vk, p, nx, ny, nz)
                pendingRecount.add(surfels[vk]!!)
                added++
            }
        }
        if (added > 0) dirty = true
        return added
    }

    private fun makeSurfel(vk: Long, p: FloatArray, nx: Float, ny: Float, nz: Float): Cell = Cell(vk).apply {
        surfel = true
        center.set(p[0] + nx * SURFACE_LIFT, p[1] + ny * SURFACE_LIFT, p[2] + nz * SURFACE_LIFT)
        normal.set(nx, ny, nz)
        // 법선에 수직인 두 축(수평 축을 먼저 잡아 타일이 가지런하게). 바닥·천장은 x축
        var ax = -nz
        var ay = 0f
        var az = nx
        var la = sqrt(ax * ax + az * az)
        if (la < 0.2f) {
            ax = 1f; ay = 0f; az = 0f; la = 1f
        }
        ax /= la; ay /= la; az /= la
        val bx = ny * az - nz * ay
        val by = nz * ax - nx * az
        val bz = nx * ay - ny * ax
        axisU.set(ax * SURFEL_HALF, ay * SURFEL_HALF, az * SURFEL_HALF)
        axisV.set(bx * SURFEL_HALF, by * SURFEL_HALF, bz * SURFEL_HALF)
        extended = false
        confirmed = true
        visible = true
    }

    /** 평면 칸에 덮이지 않은 표면 조각 */
    private fun drawableSurfels(): Sequence<Cell> =
        surfels.values.asSequence().filter { !planeVoxels.contains(it.key) }

    private fun valid(w: FloatArray, i: Int) = !w[i * 3].isNaN()

    private fun dist(a: FloatArray, b: FloatArray): Float {
        val dx = a[0] - b[0]
        val dy = a[1] - b[1]
        val dz = a[2] - b[2]
        return sqrt(dx * dx + dy * dy + dz * dz)
    }

    private fun voxelKey(x: Float, y: Float, z: Float): Long {
        fun q(v: Float) = floor(v / SURFEL_VOXEL).toLong() and 0x1FFFFFL
        return (q(x) shl 42) or (q(y) shl 21) or q(z)
    }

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
        for (c in surfels.values) {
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
        for (c in active.asSequence() + surfels.values.asSequence()) {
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
