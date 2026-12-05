package com.studio3.discover

import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity: flutter_stripe's card field and payment sheet need a fragment host.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The event page asks before drawing a Google map, so a build without a key shows the
        // address rather than a blank grey map (testing fix #29; lib/widgets/events/event_venue_map.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "studio3/maps")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasGoogleMapsKey" -> result.success(googleMapsKey().isNotBlank())
                    else -> result.notImplemented()
                }
            }
    }

    private fun googleMapsKey(): String = try {
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getApplicationInfo(
                packageName,
                PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
        }
        info.metaData?.getString("com.google.android.geo.API_KEY").orEmpty()
    } catch (_: PackageManager.NameNotFoundException) {
        ""
    }
}
