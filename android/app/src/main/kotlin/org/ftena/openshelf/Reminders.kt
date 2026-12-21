package org.ftena.openshelf

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/** Books to give back: kept here so that they survive a restart of the phone. */
object Reminders {
    private const val PREFS = "reminders"
    private const val LIST = "list"
    private const val NAME = "channelName"
    private const val CHANNEL = "returns"
    const val EXTRA_INDEX = "index"

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun load(context: Context): JSONArray =
        try { JSONArray(prefs(context).getString(LIST, "[]")) } catch (e: Exception) { JSONArray() }

    private fun pending(context: Context, index: Int): PendingIntent = PendingIntent.getBroadcast(
        context, index, Intent(context, ReminderReceiver::class.java).putExtra(EXTRA_INDEX, index),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    fun set(context: Context, reminders: List<Map<String, Any?>>, channelName: String) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (i in 0 until load(context).length()) alarms.cancel(pending(context, i))
        val list = JSONArray()
        for (r in reminders) {
            list.put(JSONObject().put("at", (r["at"] as Number).toLong()).put("title", r["title"]).put("text", r["text"]))
        }
        prefs(context).edit().putString(LIST, list.toString()).putString(NAME, channelName).commit()
        schedule(context)
    }

    /** Alarms do not need to be exact: a few minutes late is fine. */
    fun schedule(context: Context) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val list = load(context)
        val now = System.currentTimeMillis()
        for (i in 0 until list.length()) {
            val at = list.getJSONObject(i).getLong("at")
            if (at > now) alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(context, i))
        }
    }

    fun show(context: Context, index: Int) {
        val reminder = load(context).optJSONObject(index) ?: return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val name = prefs(context).getString(NAME, null) ?: "Pages et Pions"
            manager.createNotificationChannel(NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (open != null) {
            builder.setContentIntent(PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE))
        }
        builder.setSmallIcon(R.drawable.ic_reminder)
            .setContentTitle(reminder.optString("title"))
            .setContentText(reminder.optString("text"))
            .setAutoCancel(true)
        // Refused notifications are simply not shown by Android.
        manager.notify(index, builder.build())
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> Reminders.schedule(context)
            else -> Reminders.show(context, intent.getIntExtra(Reminders.EXTRA_INDEX, -1))
        }
    }
}
