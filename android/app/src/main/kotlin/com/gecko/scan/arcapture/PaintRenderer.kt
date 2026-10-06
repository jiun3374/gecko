package com.gecko.scan.arcapture

import android.media.Image
import android.opengl.GLES20
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/**
 * [SurfacePaint] 칸을 카메라 화면 위에 바둑판 타일(옅은 채움 + 얇은 격자선)로 그린다(GL 스레드).
 *
 * 가림 처리: ARCore 깊이 이미지(16비트 mm)를 매 프레임 텍스처로 올리고, 조각마다 화면 위치의 실제 깊이와
 * 타일까지의 깊이를 비교해 물건 뒤에 있는 부분은 그리지 않는다(ARCore 깊이 가림 예제와 같은 방식).
 * 깊이 텍스처는 GLES2 LUMINANCE_ALPHA(하위 바이트, 상위 바이트)로 올려 셰이더에서 mm 로 되돌린다.
 */
class PaintRenderer(private val paint: SurfacePaint) {

    private val vertices = FloatArray(paint.capacity * SurfacePaint.FLOATS_PER_CELL)
    private val buffer: FloatBuffer = ByteBuffer
        .allocateDirect(vertices.size * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
    private var vertexCount = 0
    private var program = 0
    private var aPosition = 0
    private var aColor = 0
    private var aUv = 0
    private var uViewProj = 0
    private var uView = 0
    private var uDepth = 0
    private var uHasDepth = 0
    private var uViewport = 0
    private var uUv0 = 0
    private var uUvX = 0
    private var uUvY = 0
    private var needsUpload = true

    private var depthTex = 0
    private var hasDepth = false
    private var depthBuf: ByteBuffer? = null

    /** 화면(VIEW_NORMALIZED, 위가 0) → 깊이 텍스처 좌표: uv = uv0 + x·uvX + y·uvY */
    private val uv0 = floatArrayOf(0f, 0f)
    private val uvX = floatArrayOf(1f, 0f)
    private val uvY = floatArrayOf(0f, 1f)

    fun createOnGlThread() {
        val vs = compile(
            GLES20.GL_VERTEX_SHADER,
            """
            uniform mat4 u_ViewProj;
            uniform mat4 u_View;
            attribute vec3 a_Position;
            attribute vec4 a_Color;
            attribute vec2 a_Uv;
            varying vec4 v_Color;
            varying vec2 v_Uv;
            varying float v_Depth;
            void main() {
              v_Color = a_Color;
              v_Uv = a_Uv;
              v_Depth = -(u_View * vec4(a_Position, 1.0)).z;
              gl_Position = u_ViewProj * vec4(a_Position, 1.0);
            }
            """.trimIndent(),
        )
        val fs = compile(
            GLES20.GL_FRAGMENT_SHADER,
            """
            precision highp float;
            uniform sampler2D u_Depth;
            uniform float u_HasDepth;
            uniform vec2 u_Viewport;
            uniform vec2 u_Uv0;
            uniform vec2 u_UvX;
            uniform vec2 u_UvY;
            varying vec4 v_Color;
            varying vec2 v_Uv;
            varying float v_Depth;
            void main() {
              if (u_HasDepth > 0.5) {
                vec2 view = vec2(gl_FragCoord.x / u_Viewport.x, 1.0 - gl_FragCoord.y / u_Viewport.y);
                vec2 tuv = u_Uv0 + view.x * u_UvX + view.y * u_UvY;
                vec4 t = texture2D(u_Depth, tuv);
                float mm = t.r * 255.0 + t.a * 255.0 * 256.0;
                float real = mm * 0.001;
                // 실제 표면보다 확실히 뒤(물건에 가림)면 그리지 않는다. 깊이 0 = 측정 없음.
                if (real > 0.0 && v_Depth > real * 1.04 + 0.06) discard;
              }
              // 옅은 채움 + 칸 테두리 얇은 선 → 바둑판
              vec2 e = min(v_Uv, 1.0 - v_Uv);
              float edge = min(e.x, e.y);
              float line = 1.0 - smoothstep(0.035, 0.07, edge);
              float a = mix(v_Color.a * 0.35, min(1.0, v_Color.a * 1.9), line);
              gl_FragColor = vec4(v_Color.rgb, a);
            }
            """.trimIndent(),
        )
        program = GLES20.glCreateProgram()
        GLES20.glAttachShader(program, vs)
        GLES20.glAttachShader(program, fs)
        GLES20.glLinkProgram(program)
        aPosition = GLES20.glGetAttribLocation(program, "a_Position")
        aColor = GLES20.glGetAttribLocation(program, "a_Color")
        aUv = GLES20.glGetAttribLocation(program, "a_Uv")
        uViewProj = GLES20.glGetUniformLocation(program, "u_ViewProj")
        uView = GLES20.glGetUniformLocation(program, "u_View")
        uDepth = GLES20.glGetUniformLocation(program, "u_Depth")
        uHasDepth = GLES20.glGetUniformLocation(program, "u_HasDepth")
        uViewport = GLES20.glGetUniformLocation(program, "u_Viewport")
        uUv0 = GLES20.glGetUniformLocation(program, "u_Uv0")
        uUvX = GLES20.glGetUniformLocation(program, "u_UvX")
        uUvY = GLES20.glGetUniformLocation(program, "u_UvY")

        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        depthTex = ids[0]
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, depthTex)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_NEAREST)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_NEAREST)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        hasDepth = false
        vertexCount = 0
        needsUpload = true
    }

    /** 화면 → 깊이 텍스처 좌표 변환(세 점을 ARCore 로 변환해 얻은 값): p0=(0,0), px=(1,0), py=(0,1) */
    fun setUvTransform(p0u: Float, p0v: Float, pxu: Float, pxv: Float, pyu: Float, pyv: Float) {
        uv0[0] = p0u; uv0[1] = p0v
        uvX[0] = pxu - p0u; uvX[1] = pxv - p0v
        uvY[0] = pyu - p0u; uvY[1] = pyv - p0v
    }

    /** ARCore 깊이 이미지(DEPTH16)를 텍스처로 올린다. 호출자가 image 를 닫는다. */
    fun uploadDepth(image: Image) {
        if (depthTex == 0) return
        val w = image.width
        val h = image.height
        val plane = image.planes[0]
        val src = plane.buffer.order(ByteOrder.LITTLE_ENDIAN)
        val rowStride = plane.rowStride
        val need = w * h * 2
        var buf = depthBuf
        if (buf == null || buf.capacity() < need) {
            buf = ByteBuffer.allocateDirect(need).order(ByteOrder.nativeOrder())
            depthBuf = buf
        }
        buf!!.clear()
        if (rowStride == w * 2) {
            src.position(0)
            src.limit(need)
            buf.put(src)
            src.clear()
        } else {
            val row = ByteArray(w * 2)
            for (y in 0 until h) {
                src.position(y * rowStride)
                src.get(row, 0, w * 2)
                buf.put(row)
            }
        }
        buf.position(0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, depthTex)
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 2)
        GLES20.glTexImage2D(
            GLES20.GL_TEXTURE_2D, 0, GLES20.GL_LUMINANCE_ALPHA, w, h, 0,
            GLES20.GL_LUMINANCE_ALPHA, GLES20.GL_UNSIGNED_BYTE, buf,
        )
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 4)
        hasDepth = true
    }

    fun draw(viewProj: FloatArray, view: FloatArray, viewportW: Int, viewportH: Int) {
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
        GLES20.glUniformMatrix4fv(uView, 1, false, view, 0)
        GLES20.glUniform1f(uHasDepth, if (hasDepth) 1f else 0f)
        GLES20.glUniform2f(uViewport, viewportW.toFloat(), viewportH.toFloat())
        GLES20.glUniform2f(uUv0, uv0[0], uv0[1])
        GLES20.glUniform2f(uUvX, uvX[0], uvX[1])
        GLES20.glUniform2f(uUvY, uvY[0], uvY[1])
        GLES20.glActiveTexture(GLES20.GL_TEXTURE1)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, depthTex)
        GLES20.glUniform1i(uDepth, 1)
        val stride = SurfacePaint.FLOATS_PER_VERTEX * 4
        buffer.position(0)
        GLES20.glVertexAttribPointer(aPosition, 3, GLES20.GL_FLOAT, false, stride, buffer)
        GLES20.glEnableVertexAttribArray(aPosition)
        buffer.position(3)
        GLES20.glVertexAttribPointer(aColor, 4, GLES20.GL_FLOAT, false, stride, buffer)
        GLES20.glEnableVertexAttribArray(aColor)
        buffer.position(7)
        GLES20.glVertexAttribPointer(aUv, 2, GLES20.GL_FLOAT, false, stride, buffer)
        GLES20.glEnableVertexAttribArray(aUv)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLES, 0, vertexCount)
        GLES20.glDisableVertexAttribArray(aPosition)
        GLES20.glDisableVertexAttribArray(aColor)
        GLES20.glDisableVertexAttribArray(aUv)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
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
