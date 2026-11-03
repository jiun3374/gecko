package com.gecko.scan

import android.os.Handler
import android.os.Looper
import com.gecko.scan.arcapture.ArCapturePlugin
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val arCapture = ArCapturePlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        flutterEngine.platformViewsController.registry
            .registerViewFactory(ArCapturePlugin.VIEW_TYPE, arCapture.viewFactory)

        // 스캔 사진을 폰 앨범으로 복사 (업로드 화면 '앨범에 저장'),
        // 3D 모델을 다운로드 폴더로 복사 (뷰어 'PLY 저장')
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gecko/media")
            .setMethodCallHandler { call, result ->
                val work: () -> Any = when (call.method) {
                    "saveToAlbum" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        val album = call.argument<String>("album") ?: "scan"
                        { MediaSaver.saveToAlbum(this, paths, album) }
                    }
                    "saveToDownloads" -> {
                        val path = call.argument<String>("path") ?: ""
                        val fileName = call.argument<String>("fileName") ?: ""
                        { MediaSaver.saveToDownloads(this, path, fileName) }
                    }
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                io.execute {
                    try {
                        val out = work()
                        main.post { result.success(out) }
                    } catch (e: Exception) {
                        main.post { result.error("SAVE_FAILED", e.message, null) }
                    }
                }
            }
    }
}
