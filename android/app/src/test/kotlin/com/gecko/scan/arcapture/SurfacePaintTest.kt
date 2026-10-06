package com.gecko.scan.arcapture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SurfacePaintTest {

    /** 1×1m 바닥(0,0)~(1,1), y = 0 */
    private fun floor(y: Float = 0f) = SurfacePaint.PlaneInput(
        kind = SurfacePaint.FLOOR,
        center = floatArrayOf(0.5f, y, 0.5f),
        normal = floatArrayOf(0f, 1f, 0f),
        polygon = floatArrayOf(0f, y, 0f, 1f, y, 0f, 1f, y, 1f, 0f, y, 1f),
    )

    /** 바닥을 내려다보는 카메라(camera→world, 열 우선): −z가 월드 −y. */
    private fun lookDown(x: Float, h: Float, z: Float) = floatArrayOf(
        1f, 0f, 0f, 0f,
        0f, 0f, -1f, 0f,
        0f, 1f, 0f, 0f,
        x, h, z, 1f,
    )

    private fun view(m: FloatArray, depth: SurfacePaint.DepthSample? = null) =
        SurfacePaint.View(m, 500f, 500f, 320f, 240f, 640, 480, depth)

    private fun depth(m: FloatArray, value: Float) = SurfacePaint.DepthSample(
        m, 32, 24, FloatArray(32 * 24) { value }, 25f, 25f, 16f, 12f,
    )

    private fun paint() = SurfacePaint().apply {
        mode = SurfacePaint.MODE_COVERAGE
        updatePlanes(listOf(floor()))
    }

    private fun levels(p: SurfacePaint) = p.activeCells.map { it.level }

    @Test
    fun floorBecomesTenCentimeterCells() {
        val p = paint()
        assertEquals(100, p.activeCells.size)
        val out = FloatArray(200 * SurfacePaint.FLOATS_PER_CELL)
        assertEquals(100 * 6, p.buildVertices(out))
        assertEquals(100 to 0, p.stats())
    }

    @Test
    fun onePhotoIsYellowTwoAnglesClear() {
        val p = paint()
        p.addView(view(lookDown(0.5f, 1.5f, 0.5f)))
        assertTrue(levels(p).all { it == 1 })
        // 같은 자리에서 한 번 더 → 각도가 같으므로 그대로
        p.addView(view(lookDown(0.5f, 1.5f, 0.5f)))
        assertTrue(levels(p).all { it == 1 })
        // 50cm 옆에서 → 각도가 달라 지워진다
        p.addView(view(lookDown(1.0f, 1.5f, 0.5f)))
        assertTrue(levels(p).count { it == 2 } > 50)
        val out = FloatArray(200 * SurfacePaint.FLOATS_PER_CELL)
        assertEquals((100 - p.stats().second) * 6, p.buildVertices(out))
    }

    @Test
    fun blockedPhotoDoesNotCount() {
        val p = paint()
        val m = lookDown(0.5f, 1.5f, 0.5f)
        // 찍을 때 0.5m 앞에 물건이 있었다(바닥은 1.5m)
        p.addView(view(m, depth(m, 0.5f)))
        assertTrue(levels(p).all { it == 0 })
        p.addView(view(m, depth(m, 1.5f)))
        assertTrue(levels(p).all { it == 1 })
    }

    @Test
    fun cellsAddedLaterCountEarlierPhotos() {
        val p = SurfacePaint().apply { mode = SurfacePaint.MODE_COVERAGE }
        p.addView(view(lookDown(0.5f, 1.5f, 0.5f)))
        p.updatePlanes(listOf(floor()))
        assertEquals(100 to 0, p.stats())
        assertTrue(levels(p).all { it == 1 })
    }

    @Test
    fun objectInFrontHidesCells() {
        val p = paint()
        val m = lookDown(0.5f, 1.5f, 0.5f)
        p.updateVisibility(depth(m, 0.6f))
        assertTrue(p.activeCells.none { it.visible })
        p.updateVisibility(depth(m, 1.5f))
        assertTrue(p.activeCells.all { it.visible })
    }

    @Test
    fun wallExtendsToFloorOnlyWhereDepthAgrees() {
        // 벽: x = 0..1, z = 2, 높이 0.8~1.2m 조각만 인식됨. 법선은 −z(방 안쪽).
        val wall = SurfacePaint.PlaneInput(
            kind = SurfacePaint.WALL,
            center = floatArrayOf(0.5f, 1f, 2f),
            normal = floatArrayOf(0f, 0f, -1f),
            polygon = floatArrayOf(0f, 0.8f, 2f, 1f, 0.8f, 2f, 1f, 1.2f, 2f, 0f, 1.2f, 2f),
        )
        val p = SurfacePaint().apply { mode = SurfacePaint.MODE_COVERAGE }
        p.updatePlanes(listOf(floor(), wall))
        val wallCells = p.activeCells.filter { it.normal[1] == 0f }
        val inside = wallCells.filter { !it.extended }
        val extended = wallCells.filter { it.extended }
        assertEquals(40, inside.size) // 10 × 4
        assertTrue(extended.size >= 10 * 18) // 바닥~2.2m로 늘림
        assertTrue(extended.none { it.visible })
        // 벽을 정면으로 보는 카메라(+z를 봄, z = 0.5, 높이 0.4 → 벽까지 1.5m)
        val m = floatArrayOf(
            -1f, 0f, 0f, 0f,
            0f, 1f, 0f, 0f,
            0f, 0f, -1f, 0f,
            0.5f, 0.4f, 0.5f, 1f,
        )
        p.updateVisibility(depth(m, 1.49f))
        val shown = extended.filter { it.visible }
        assertTrue(shown.isNotEmpty())
        assertTrue(shown.all { it.confirmed })
    }

    /** z = -2 에 선 흰 벽을 카메라(원점)가 정면으로 본 깊이 격자: cols×rows, 10cm 간격 */
    private fun wallGrid(cols: Int, rows: Int, z: Float = -2f) = FloatArray(cols * rows * 3).also { w ->
        for (r in 0 until rows) for (c in 0 until cols) {
            val i = (r * cols + c) * 3
            w[i] = (c - cols / 2) * 0.1f
            w[i + 1] = 1.95f - r * 0.2f // 위(1.95m)부터 아래로 — 벽은 바닥 근처부터 높이 이어진다
            w[i + 2] = z
        }
    }

    private val floorAt0 = SurfacePaint.PlaneInput(
        kind = SurfacePaint.FLOOR,
        center = floatArrayOf(0f, 0f, 0f),
        normal = floatArrayOf(0f, 1f, 0f),
        polygon = floatArrayOf(-2f, 0f, -2f, 2f, 0f, -2f, 2f, 0f, 2f, -2f, 0f, 2f),
    )

    /** 깊이 기기 설정(평면 타일 끔) + 바닥 y=0 인식 */
    private fun shell(mode: Int = SurfacePaint.MODE_OFF) = SurfacePaint().apply {
        this.mode = mode
        usePlaneTiles = false
        updatePlanes(listOf(floorAt0))
    }

    @Test
    fun depthSurfacesBecomeNonOverlappingGridTiles() {
        val p = shell(SurfacePaint.MODE_SCAN)
        val cam = floatArrayOf(0f, 1.5f, 0f)
        // 한 번 본 면은 잡음일 수 있어 아직 안 그린다
        assertEquals(0, p.addSurfels(wallGrid(10, 8), 10, 8, cam))
        val out = FloatArray(p.capacity * SurfacePaint.FLOATS_PER_CELL)
        assertEquals(0, p.buildVertices(out))
        // 두 번째 프레임에서 보인다
        val shown = p.addSurfels(wallGrid(10, 8), 10, 8, cam)
        assertTrue(shown >= 30)
        val n = p.buildVertices(out) / 6
        assertEquals(shown, n)
        // 바둑판: 타일 중심의 x(벽을 따라)와 y(높이)는 10cm 칸 가운데(…05)에 놓이고, 서로 겹치지 않는다
        val centers = HashSet<Pair<Int, Int>>()
        for (i in 0 until n) {
            var cx = 0f
            var cy = 0f
            for (k in 0 until 6) {
                cx += out[(i * 6 + k) * SurfacePaint.FLOATS_PER_VERTEX] / 6
                cy += out[(i * 6 + k) * SurfacePaint.FLOATS_PER_VERTEX + 1] / 6
            }
            val gx = Math.round((cx - 0.05f) * 1000) % 100
            val gy = Math.round((cy - 0.05f) * 1000) % 100
            assertEquals("x 칸 가운데", 0, (gx + 100) % 100)
            assertEquals("y 칸 가운데", 0, (gy + 100) % 100)
            assertTrue("겹침", centers.add(Math.round(cx * 100) to Math.round(cy * 100)))
        }
    }

    @Test
    fun depthEdgesAndMissingPointsAreSkipped() {
        val cam = floatArrayOf(0f, 1.5f, 0f)
        val w = wallGrid(10, 8)
        for (k in 0 until 3) w[(3 * 10 + 4) * 3 + k] = Float.NaN // 측정 없는 칸
        val p = shell()
        p.addSurfels(w, 10, 8, cam)
        val n = p.addSurfels(w, 10, 8, cam)
        val q = shell()
        q.addSurfels(wallGrid(10, 8), 10, 8, cam)
        val full = q.addSurfels(wallGrid(10, 8), 10, 8, cam)
        assertTrue(n < full)
    }

    @Test
    fun roomAngleFollowsTallWallsAndResetsGridBeforePhotos() {
        val p = SurfacePaint().apply { usePlaneTiles = false }
        // 30° 돌아간 방의 키 큰 벽(높이 0~2m)
        val a = Math.toRadians(30.0).toFloat()
        val n = floatArrayOf(kotlin.math.cos(a), 0f, kotlin.math.sin(a))
        val wall = SurfacePaint.PlaneInput(
            kind = SurfacePaint.WALL,
            center = floatArrayOf(0f, 1f, 0f),
            normal = n,
            polygon = floatArrayOf(-n[2], 0f, n[0], n[2], 0f, -n[0], n[2], 2f, -n[0], -n[2], 2f, n[0]),
        )
        p.updatePlanes(listOf(wall))
        assertEquals(30.0, Math.toDegrees(p.roomAngle.toDouble()), 0.5)
        // 키 작은 가구 앞면(높이 0.5m)은 방향에 쓰지 않는다
        val q = SurfacePaint()
        val low = SurfacePaint.PlaneInput(
            kind = SurfacePaint.WALL, center = floatArrayOf(0f, 0.3f, 0f), normal = n,
            polygon = floatArrayOf(-n[2], 0f, n[0], n[2], 0f, -n[0], n[2], 0.5f, -n[0], -n[2], 0.5f, n[0]),
        )
        q.updatePlanes(listOf(low))
        assertEquals(0f, q.roomAngle, 1e-6f)
    }

    @Test
    fun roughSurfacesLikeBlanketsAreNotPainted() {
        val cam = floatArrayOf(0f, 1.5f, 0f)
        // 이불처럼 울퉁불퉁: 칸마다 앞뒤로 ±6cm 들쭉날쭉
        val w = wallGrid(10, 8)
        for (i in 0 until 10 * 8) w[i * 3 + 2] += if ((i * 7 + i / 10 * 3) % 3 == 0) 0.06f else -0.06f
        val p = shell()
        p.addSurfels(w, 10, 8, cam)
        val rough = p.addSurfels(w, 10, 8, cam)
        val q = shell()
        q.addSurfels(wallGrid(10, 8), 10, 8, cam)
        val flat = q.addSurfels(wallGrid(10, 8), 10, 8, cam)
        assertTrue("rough=$rough flat=$flat", rough < flat / 2)
    }

    @Test
    fun verticesCarryTileUvForGridLines() {
        val p = shell(SurfacePaint.MODE_SCAN)
        val cam = floatArrayOf(0f, 1.5f, 0f)
        p.addSurfels(wallGrid(10, 8), 10, 8, cam)
        p.addSurfels(wallGrid(10, 8), 10, 8, cam)
        val out = FloatArray(p.capacity * SurfacePaint.FLOATS_PER_CELL)
        assertTrue(p.buildVertices(out) > 0)
        // 첫 타일 여섯 꼭짓점의 uv 는 0 또는 1
        for (k in 0 until 6) {
            val u = out[k * SurfacePaint.FLOATS_PER_VERTEX + 7]
            val v = out[k * SurfacePaint.FLOATS_PER_VERTEX + 8]
            assertTrue(u == 0f || u == 1f)
            assertTrue(v == 0f || v == 1f)
        }
    }

    @Test
    fun onlyRoomShellIsPainted_furnitureAndCeilingAreNot() {
        val cam = floatArrayOf(0f, 1.5f, 0f)
        // 의자 등받이처럼 낮은 세로 면(0.2~0.8m)은 벽이 아니다
        val chair = FloatArray(10 * 6 * 3).also { w ->
            for (r in 0 until 6) for (c in 0 until 10) {
                val i = (r * 10 + c) * 3
                w[i] = (c - 5) * 0.1f
                w[i + 1] = 0.8f - r * 0.12f
                w[i + 2] = -1.2f
            }
        }
        val p = shell(SurfacePaint.MODE_SCAN)
        p.addSurfels(chair, 10, 6, cam)
        p.addSurfels(chair, 10, 6, cam)
        val out = FloatArray(p.capacity * SurfacePaint.FLOATS_PER_CELL)
        assertEquals("의자", 0, p.buildVertices(out))
        // 바닥 없이(인식 전)는 아무것도 칠하지 않는다
        val q = SurfacePaint().apply { mode = SurfacePaint.MODE_SCAN; usePlaneTiles = false }
        q.addSurfels(wallGrid(10, 8), 10, 8, cam)
        q.addSurfels(wallGrid(10, 8), 10, 8, cam)
        assertEquals(0, q.buildVertices(out))
    }

    @Test
    fun noisyWallBecomesOneFlatLayer() {
        val cam = floatArrayOf(0f, 1.5f, 0f)
        val p = shell(SurfacePaint.MODE_SCAN)
        // 같은 벽을 깊이 ±4cm 오차로 여러 번 봐도(예전엔 25cm 경계에서 두 겹으로 갈라짐) 한 겹
        for ((k, dz) in listOf(-0.04f, 0.03f, -0.02f, 0.04f).withIndex()) {
            p.addSurfels(wallGrid(10, 8, z = -2.12f + dz), 10, 8, cam)
        }
        val out = FloatArray(p.capacity * SurfacePaint.FLOATS_PER_CELL)
        val n = p.buildVertices(out) / 6
        assertTrue(n > 0)
        val zs = HashSet<Int>()
        for (i in 0 until n) zs.add(Math.round(out[i * 6 * SurfacePaint.FLOATS_PER_VERTEX + 2] * 100))
        assertEquals("모든 벽 타일이 같은 깊이", 1, zs.size)
    }

    @Test
    fun manualWallsSnapTilesAndIgnoreOtherVerticalSurfaces() {
        val cam = floatArrayOf(0f, 1.5f, 0f)
        val p = shell(SurfacePaint.MODE_SCAN)
        // 사용자가 찍은 벽: z = -2 (x -1..1). 깊이는 -2.12 로 어긋나게 들어와도 벽 평면(-2)에 붙는다
        p.setManualWalls(0f, listOf(floatArrayOf(-1f, -2f, 1f, -2f)))
        p.addSurfels(wallGrid(10, 8, z = -2.12f), 10, 8, cam)
        p.addSurfels(wallGrid(10, 8, z = -2.12f), 10, 8, cam)
        val out = FloatArray(p.capacity * SurfacePaint.FLOATS_PER_CELL)
        val n = p.buildVertices(out) / 6
        assertTrue(n > 0)
        for (i in 0 until n) {
            val z = out[i * 6 * SurfacePaint.FLOATS_PER_VERTEX + 2]
            assertEquals(-2f, z, 0.02f)
        }
        // 찍은 벽에서 먼 세로 면(건조대 z = -1.2)은 칠하지 않는다
        val before = p.buildVertices(out)
        p.addSurfels(wallGrid(10, 8, z = -1.2f), 10, 8, cam)
        p.addSurfels(wallGrid(10, 8, z = -1.2f), 10, 8, cam)
        assertEquals(before, p.buildVertices(out))
    }
}
