package com.gecko.scan.arcapture

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.ExifInterface
import android.media.Image
import java.io.File
import java.io.FileOutputStream

/** ARCore CPU 이미지(YUV_420_888)를 복사해 둔 NV21 버퍼. Image를 빨리 닫기 위해 복사한다. */
class YuvFrame(val width: Int, val height: Int, val nv21: ByteArray)

class FrameGrabber {

    /** YUV_420_888 → NV21 (행/픽셀 stride 처리). 호출 후 image는 호출자가 닫는다. */
    fun copyYuv(image: Image): YuvFrame {
        val w = image.width
        val h = image.height
        val out = ByteArray(w * h * 3 / 2)
        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]

        val yBuf = yPlane.buffer
        val yRowStride = yPlane.rowStride
        val yPixelStride = yPlane.pixelStride
        var pos = 0
        if (yPixelStride == 1 && yRowStride == w) {
            yBuf.position(0)
            yBuf.get(out, 0, w * h)
            pos = w * h
        } else {
            for (r in 0 until h) {
                val rowStart = r * yRowStride
                for (c in 0 until w) {
                    out[pos++] = yBuf.get(rowStart + c * yPixelStride)
                }
            }
        }

        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer
        val uvRowStride = vPlane.rowStride
        val uvPixelStride = vPlane.pixelStride
        for (r in 0 until h / 2) {
            val rowStart = r * uvRowStride
            for (c in 0 until w / 2) {
                val idx = rowStart + c * uvPixelStride
                out[pos++] = vBuf.get(idx)
                out[pos++] = uBuf.get(idx)
            }
        }
        return YuvFrame(w, h, out)
    }

    /** 휘도 라플라시안 분산(2픽셀 간격 샘플). 클수록 선명. */
    fun sharpness(f: YuvFrame): Double {
        val w = f.width
        val h = f.height
        val y = f.nv21
        var sum = 0.0
        var sumSq = 0.0
        var n = 0
        var r = 2
        while (r < h - 2) {
            var c = 2
            while (c < w - 2) {
                val i = r * w + c
                val lap = (y[i - w].toInt() and 0xFF) +
                    (y[i + w].toInt() and 0xFF) +
                    (y[i - 1].toInt() and 0xFF) +
                    (y[i + 1].toInt() and 0xFF) -
                    4 * (y[i].toInt() and 0xFF)
                sum += lap
                sumSq += lap.toDouble() * lap
                n++
                c += 2
            }
            r += 2
        }
        if (n == 0) return 0.0
        val mean = sum / n
        return sumSq / n - mean * mean
    }

    /**
     * 센서 방향(가로) 그대로 JPEG 저장하고, 찍을 때 폰 방향을 EXIF Orientation 에 적는다.
     * 픽셀은 돌리지 않는다 — 포즈·intrinsics·커버리지 계산이 모두 센서 방향 기준이고,
     * 서버(preprocess)와 갤러리는 EXIF 를 보고 세운다. 세로로 찍은 사진이 가로로 올라가던 문제의 원인.
     * 임시 파일에 쓴 뒤 이름을 바꿔 반쯤 쓴 파일이 남지 않게 한다.
     */
    fun writeJpeg(f: YuvFrame, path: String, quality: Int, exifOrientation: Int = ExifInterface.ORIENTATION_NORMAL) {
        val target = File(path)
        target.parentFile?.mkdirs()
        val tmp = File("$path.tmp")
        FileOutputStream(tmp).use { out ->
            val ok = YuvImage(f.nv21, ImageFormat.NV21, f.width, f.height, null)
                .compressToJpeg(Rect(0, 0, f.width, f.height), quality, out)
            if (!ok) throw IllegalStateException("JPEG 인코딩 실패")
        }
        if (exifOrientation != ExifInterface.ORIENTATION_NORMAL) {
            ExifInterface(tmp.path).apply {
                setAttribute(ExifInterface.TAG_ORIENTATION, exifOrientation.toString())
                saveAttributes()
            }
        }
        if (target.exists()) target.delete()
        if (!tmp.renameTo(target)) throw IllegalStateException("파일 이름 변경 실패: $path")
    }

    companion object {
        /**
         * 센서 방향 이미지를 화면 방향으로 세우려면 몇 도 돌려야 하는지 → EXIF Orientation.
         * [sensorOrientation]: CameraCharacteristics.SENSOR_ORIENTATION(보통 90), [displayRotation]: Surface.ROTATION_*.
         */
        fun exifOrientationFor(sensorOrientation: Int, displayRotation: Int): Int {
            val displayDeg = when (displayRotation) {
                android.view.Surface.ROTATION_90 -> 90
                android.view.Surface.ROTATION_180 -> 180
                android.view.Surface.ROTATION_270 -> 270
                else -> 0
            }
            return when (((sensorOrientation - displayDeg) % 360 + 360) % 360) {
                90 -> ExifInterface.ORIENTATION_ROTATE_90
                180 -> ExifInterface.ORIENTATION_ROTATE_180
                270 -> ExifInterface.ORIENTATION_ROTATE_270
                else -> ExifInterface.ORIENTATION_NORMAL
            }
        }
    }
}
