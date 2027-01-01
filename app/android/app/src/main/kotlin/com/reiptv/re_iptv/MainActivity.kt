package com.reiptv.re_iptv

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Off the main thread: making the key the first time can take a while.
        MethodChannel(
            messenger,
            "com.reiptv.re_iptv/secrets",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "protect" -> result.success(SecretKeystore.protect(call.arguments()!!))
                    "unprotect" -> result.success(SecretKeystore.unprotect(call.arguments()!!))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("keystore", e.javaClass.simpleName, null)
            }
        }
    }
}
