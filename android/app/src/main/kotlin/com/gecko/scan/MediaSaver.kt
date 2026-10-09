package com.gecko.scan

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File

/**
 * 스캔 사진을 폰 앨범(사진 앱)에 복사한다. 앱 전용 폴더의 원본은 그대로 둔다.
 * Android 10+ : MediaStore 로 Pictures/Gecko/<앨범> 에 저장(권한 불필요).
 * 그 아래 버전은 공용 Pictures 폴더에 직접 쓰고 미디어 스캔(WRITE_EXTERNAL_STORAGE 필요 — 지원 안 함).
 */
object MediaSaver {
    private val SAFE = Regex("[^0-9A-Za-z가-힣 _.-]")

    /** 저장한 장수. */
    fun saveToAlbum(context: Context, paths: List<String>, album: String): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            throw UnsupportedOperationException("Android 10 이상에서만 앨범 저장을 지원합니다")
        }
        val folder = album.replace(SAFE, "").trim().ifEmpty { "scan" }
        val resolver = context.contentResolver
        var saved = 0
        for (p in paths) {
            val f = File(p)
            if (!f.isFile) continue
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, f.name)
                put(MediaStore.Images.Media.MIME_TYPE, if (f.name.endsWith(".png", true)) "image/png" else "image/jpeg")
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Gecko/$folder")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: continue
            try {
                resolver.openOutputStream(uri)!!.use { out -> f.inputStream().use { it.copyTo(out) } }
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                saved++
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        }
        return saved
    }
}
