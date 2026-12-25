package org.ftena.openshelf

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Where the "Scan" shortcut of the icon leads. It cannot name MainActivity,
 * which is disabled when a coloured icon is used, and Android would restart
 * the app from scratch, losing a form being filled in. This opens the app
 * through the icon in use, as it was left.
 */
class ScanShortcutActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            // Closes the camera if it is already open, and keeps the rest.
            it.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            it.putExtra(EXTRA_SCAN, true)
            startActivity(it)
        }
        finish()
    }

    companion object {
        const val EXTRA_SCAN = "org.ftena.openshelf.SCAN"
    }
}
