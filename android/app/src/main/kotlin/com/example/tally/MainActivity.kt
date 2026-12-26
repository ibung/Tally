package com.example.tally

import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Activity dibuat ulang oleh sistem (mis. proses dimatikan di latar belakang) membawa
        // kembali intent lamanya. Kalau intent itu dari ketukan notifikasi, form catat akan
        // terbuka lagi padahal tidak ada yang diketuk, jadi jadikan intent biasa.
        if (savedInstanceState != null && intent?.action != Intent.ACTION_MAIN) {
            intent = Intent(intent).setAction(Intent.ACTION_MAIN)
        }
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
        window.navigationBarColor = Color.WHITE
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.tally/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getTimeZoneId" -> result.success(TimeZone.getDefault().id)
                    "getManufacturer" -> result.success(Build.MANUFACTURER)
                    "openAppInfo" -> {
                        startActivity(
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null),
                            )
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
