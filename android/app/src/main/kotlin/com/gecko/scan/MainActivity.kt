package com.gecko.scan

import com.gecko.scan.arcapture.ArCapturePlugin
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val arCapture = ArCapturePlugin(this, flutterEngine.dartExecutor.binaryMessenger)
        flutterEngine.platformViewsController.registry
            .registerViewFactory(ArCapturePlugin.VIEW_TYPE, arCapture.viewFactory)
    }
}
