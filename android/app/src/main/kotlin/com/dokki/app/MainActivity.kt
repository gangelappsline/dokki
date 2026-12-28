package com.dokki.app

import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dokki/uri").setMethodCallHandler { call, result ->
            if (call.method != "readUri") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val source = call.argument<String>("uri") ?: throw IllegalArgumentException("URI vacía")
                // El escáner devuelve content://; solo ContentResolver puede abrir ese flujo.
                val bytes = contentResolver.openInputStream(Uri.parse(source))?.use { it.readBytes() }
                    ?: throw IllegalStateException("No se pudo abrir el escaneo")
                result.success(bytes)
            } catch (e: Exception) {
                result.error("READ_URI", e.message, null)
            }
        }
    }
}
