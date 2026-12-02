package io.devartel.opengym

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

// FlutterFragmentActivity: the health plugin asks Health Connect for
// permission through registerForActivityResult (Android 14).
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        HealthSegmentChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }
}
