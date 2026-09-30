package com.gecko.scan.arcapture

import android.media.ExifInterface
import android.view.Surface
import org.junit.Assert.assertEquals
import org.junit.Test

class FrameGrabberTest {
    @Test
    fun portraitPhoneNeedsRotate90() {
        // 센서 90°(가로) 이미지를 세로 화면에 맞추려면 90° 회전
        assertEquals(ExifInterface.ORIENTATION_ROTATE_90, FrameGrabber.exifOrientationFor(90, Surface.ROTATION_0))
    }

    @Test
    fun landscapeLeftIsNormal() {
        assertEquals(ExifInterface.ORIENTATION_NORMAL, FrameGrabber.exifOrientationFor(90, Surface.ROTATION_90))
    }

    @Test
    fun upsideDownAndLandscapeRight() {
        assertEquals(ExifInterface.ORIENTATION_ROTATE_180, FrameGrabber.exifOrientationFor(90, Surface.ROTATION_270))
        assertEquals(ExifInterface.ORIENTATION_ROTATE_270, FrameGrabber.exifOrientationFor(90, Surface.ROTATION_180))
    }

    @Test
    fun sensorZeroPortrait() {
        assertEquals(ExifInterface.ORIENTATION_NORMAL, FrameGrabber.exifOrientationFor(0, Surface.ROTATION_0))
    }
}
