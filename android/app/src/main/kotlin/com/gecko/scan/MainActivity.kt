package com.gecko.scan

import android.content.Intent
import com.gecko.scan.arcapture.ArCapturePlugin
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val arCapture = ArCapturePlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        flutterEngine.platformViewsController.registry
            .registerViewFactory(ArCapturePlugin.VIEW_TYPE, arCapture.viewFactory)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gecko/unity")
            .setMethodCallHandler { call, result ->
                if (call.method == "launchUnity") {
                    val intent = Intent(this, com.unity3d.player.UnityPlayerActivity::class.java)
                    // Optional argument: 다운로드된 모델 디렉토리 경로 (chunk/color/other/pos/sh.bytes + cameras.json).
                    // null이면 Unity는 빈 씬으로 뜸 (StreamingAssets fallback도 김은서 export에서 빠짐).
                    val loadPath = call.argument<String>("loadPath")
                    if (!loadPath.isNullOrEmpty()) {
                        intent.putExtra("loadPath", loadPath)
                    }
                    startActivity(intent)
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
    }
}
