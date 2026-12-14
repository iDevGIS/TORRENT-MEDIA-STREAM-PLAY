package com.idevgis.tmspdeck

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity: the Flutter engine is shared with the background playback service (audio_service)
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // "browser": a link of link.idevgis.com that is not this app's to open goes to the phone's browser. A plain
        // VIEW intent (url_launcher, a Custom Tab too) comes straight back here, since Android gives this app that
        // site's links: it went round for ever. So the intent names the browser's package.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tmsp/browser").setMethodCallHandler { call, result ->
            if (call.method != "open") return@setMethodCallHandler result.notImplemented()
            try {
                val uri = Uri.parse(call.arguments as String)
                // the phone's own browser: whoever opens a web address that is nobody's in particular
                val any = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com/")).addCategory(Intent.CATEGORY_BROWSABLE)
                val pkg = packageManager.resolveActivity(any, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName
                val i = if (pkg != null && pkg != "android" && pkg != packageName) {
                    Intent(Intent.ACTION_VIEW, uri).setPackage(pkg)
                } else {
                    // no browser set as the phone's: the system asks which one
                    Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_BROWSER).setData(uri)
                }
                startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(true)
            } catch (e: Exception) {
                result.success(false)
            }
        }
    }
}
