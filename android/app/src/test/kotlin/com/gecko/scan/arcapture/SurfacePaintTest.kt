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
            w[i + 1] = 1.5f - (r - rows / 2) * 0.1f
            w[i + 2] = z
        }
    }

    @Test
    fun depthSurfacesBecomeTilesFacingCamera() {
        val p = SurfacePaint().apply { mode = SurfacePaint.MODE_SCAN }
        val added = p.addSurfels(wallGrid(10, 8), 10, 8, floatArrayOf(0f, 1.5f, 0f))
        assertTrue(added >= 30)
        assertEquals(added, p.surfelCount)
        val out = FloatArray(p.capacity * SurfacePaint.FLOATS_PER_CELL)
        assertEquals(added * 6, p.buildVertices(out))
        // 같은 곳을 다시 봐도 늘어나지 않는다
        assertEquals(0, p.addSurfels(wallGrid(10, 8), 10, 8, floatArrayOf(0f, 1.5f, 0f)))
    }

    @Test
    fun depthEdgesAndMissingPointsAreSkipped() {
        val p = SurfacePaint()
        val w = wallGrid(10, 8)
        for (k in 0 until 3) w[(3 * 10 + 4) * 3 + k] = Float.NaN // 측정 없는 칸
        val n = p.addSurfels(w, 10, 8, floatArrayOf(0f, 1.5f, 0f))
        val full = SurfacePaint().addSurfels(wallGrid(10, 8), 10, 8, floatArrayOf(0f, 1.5f, 0f))
        assertTrue(n < full)
    }

    @Test
    fun surfelsUnderPlaneTilesAreNotDrawnTwice() {
        // 같은 자리에 인식된 벽 평면이 있으면 조각은 그리지 않는다
        val wall = SurfacePaint.PlaneInput(
            kind = SurfacePaint.WALL,
            center = floatArrayOf(0f, 1.5f, -2f),
            normal = floatArrayOf(0f, 0f, 1f),
            polygon = floatArrayOf(-1f, 1f, -2f, 1f, 1f, -2f, 1f, 2f, -2f, -1f, 2f, -2f),
        )
        val p = SurfacePaint().apply { mode = SurfacePaint.MODE_SCAN }
        p.updatePlanes(listOf(wall))
        val planeTiles = p.activeCells.count { it.visible }
        p.addSurfels(wallGrid(10, 8), 10, 8, floatArrayOf(0f, 1.5f, 0f))
        val out = FloatArray(p.capacity * SurfacePaint.FLOATS_PER_CELL)
        val drawn = p.buildVertices(out) / 6
        assertTrue("plane=$planeTiles drawn=$drawn", drawn < planeTiles + 15)
    }
}
