package com.gecko.scan.arcapture

import android.opengl.GLES20
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/** [SurfacePaint] 칸을 카메라 화면 위에 반투명 타일로 그린다(GL 스레드). */
class PaintRenderer(private val paint: SurfacePaint) {

    private val vertices = FloatArray(paint.maxCells * SurfacePaint.FLOATS_PER_CELL)
    private val buffer: FloatBuffer = ByteBuffer
        .allocateDirect(vertices.size * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
    private var vertexCount = 0
    private var program = 0
    private var aPosition = 0
    private var aColor = 0
    private var uViewProj = 0
    private var needsUpload = true

    fun createOnGlThread() {
        val vs = compile(
            GLES20.GL_VERTEX_SHADER,
            """
            uniform mat4 u_ViewProj;
            attribute vec3 a_Position;
            attribute vec4 a_Color;
            varying vec4 v_Color;
            void main() {
              v_Color = a_Color;
              gl_Position = u_ViewProj * vec4(a_Position, 1.0);
            }
            """.trimIndent(),
        )
        val fs = compile(
            GLES20.GL_FRAGMENT_SHADER,
            """
            precision mediump float;
            varying vec4 v_Color;
            void main() { gl_FragColor = v_Color; }
            """.trimIndent(),
        )
        program = GLES20.glCreateProgram()
        GLES20.glAttachShader(program, vs)
        GLES20.glAttachShader(program, fs)
        GLES20.glLinkProgram(program)
        aPosition = GLES20.glGetAttribLocation(program, "a_Position")
        aColor = GLES20.glGetAttribLocation(program, "a_Color")
        uViewProj = GLES20.glGetUniformLocation(program, "u_ViewProj")
        vertexCount = 0
        needsUpload = true
    }

    fun draw(viewProj: FloatArray) {
        if (program == 0) return
        if (paint.dirty || needsUpload) {
            needsUpload = false
            vertexCount = paint.buildVertices(vertices)
            buffer.clear()
            buffer.put(vertices, 0, vertexCount * SurfacePaint.FLOATS_PER_VERTEX)
        }
        if (vertexCount == 0) return
        GLES20.glUseProgram(program)
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)
        GLES20.glEnable(GLES20.GL_BLEND)
        GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA)
        GLES20.glUniformMatrix4fv(uViewProj, 1, false, viewProj, 0)
        val stride = SurfacePaint.FLOATS_PER_VERTEX * 4
        buffer.position(0)
        GLES20.glVertexAttribPointer(aPosition, 3, GLES20.GL_FLOAT, false, stride, buffer)
        GLES20.glEnableVertexAttribArray(aPosition)
        buffer.position(3)
        GLES20.glVertexAttribPointer(aColor, 4, GLES20.GL_FLOAT, false, stride, buffer)
        GLES20.glEnableVertexAttribArray(aColor)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLES, 0, vertexCount)
        GLES20.glDisableVertexAttribArray(aPosition)
        GLES20.glDisableVertexAttribArray(aColor)
        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glDepthMask(true)
    }

    private fun compile(type: Int, src: String): Int {
        val s = GLES20.glCreateShader(type)
        GLES20.glShaderSource(s, src)
        GLES20.glCompileShader(s)
        return s
    }
}
