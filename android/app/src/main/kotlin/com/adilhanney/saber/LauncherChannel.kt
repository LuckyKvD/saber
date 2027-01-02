package com.adilhanney.saber

import android.app.Activity
import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.LauncherApps
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.UserHandle
import android.os.UserManager
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Feder als Startbildschirm: App-Liste über LauncherApps (deckt Arbeitsprofile ab), Start, App-Info,
 * Deinstallieren, Schalter für die Home-Rolle (activity-alias) und Absturzzähler.
 * Es gibt bewusst kein QUERY_ALL_PACKAGES; die Sichtbarkeit kommt aus <queries> (MAIN/LAUNCHER).
 */
class LauncherChannel(private val activity: Activity) {
    private var channel: MethodChannel? = null
    private val bg = Executors.newFixedThreadPool(2)
    private val ui = Handler(Looper.getMainLooper())
    private val launcherApps by lazy { activity.getSystemService(LauncherApps::class.java) }
    private val users by lazy { activity.getSystemService(UserManager::class.java) }
    private var changeNotify: Runnable? = null
    private var mediaNotify: Runnable? = null
    private val media by lazy { MediaWatcher(activity) { mediaChanged() } }
    private var callbackRegistered = false
    private var hideWanted = false

    /** Nur wirksam, wenn Feder der Standard-Startbildschirm ist (sonst bliebe Feder als App unerreichbar). */
    fun applyHide(): Boolean {
        val home = activity.packageManager.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), PackageManager.MATCH_DEFAULT_ONLY)
        val hide = hideWanted && home?.activityInfo?.packageName == activity.packageName
        try {
            activity.getSystemService(android.app.ActivityManager::class.java).appTasks
                .forEach { it.setExcludeFromRecents(hide) }
        } catch (e: Exception) {
        }
        return hide
    }

    /** Bei jedem Vordergrund-Wechsel erneut setzen (das Task-Flag kann beim erneuten Start verloren gehen). */
    fun reapplyHide() {
        if (!hideWanted) return
        applyHide()
        ui.postDelayed({ applyHide() }, 700)
    }

    private val callback = object : LauncherApps.Callback() {
        override fun onPackageRemoved(packageName: String?, user: UserHandle?) = changed()
        override fun onPackageAdded(packageName: String?, user: UserHandle?) = changed()
        override fun onPackageChanged(packageName: String?, user: UserHandle?) = changed()
        override fun onPackagesAvailable(packageNames: Array<out String>?, user: UserHandle?, replacing: Boolean) = changed()
        override fun onPackagesUnavailable(packageNames: Array<out String>?, user: UserHandle?, replacing: Boolean) = changed()
    }

    /**
     * Warum der Prozess von Feder zuletzt beendet wurde (Android 11+): Absturz, ANR, zu wenig Speicher,
     * vom System beendet, Nutzer … Das System hält diese Einträge selbst vor; es wird nichts mitgeschrieben.
     */
    private fun exitReasons(): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        return try {
            val am = activity.getSystemService(android.app.ActivityManager::class.java)
            am.getHistoricalProcessExitReasons(activity.packageName, 0, 12).map {
                mapOf(
                    "time" to it.timestamp,
                    "reason" to when (it.reason) {
                        android.app.ApplicationExitInfo.REASON_ANR -> "ANR (App reagiert nicht)"
                        android.app.ApplicationExitInfo.REASON_CRASH -> "Absturz (Java/Kotlin)"
                        android.app.ApplicationExitInfo.REASON_CRASH_NATIVE -> "Absturz (nativ)"
                        android.app.ApplicationExitInfo.REASON_LOW_MEMORY -> "Zu wenig Speicher (vom System beendet)"
                        android.app.ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "Zu hoher Ressourcenverbrauch"
                        android.app.ApplicationExitInfo.REASON_USER_REQUESTED -> "Vom Nutzer beendet"
                        android.app.ApplicationExitInfo.REASON_USER_STOPPED -> "Vom Nutzer gestoppt"
                        android.app.ApplicationExitInfo.REASON_SIGNALED -> "Signal (z. B. Speicherräuber/Killer)"
                        android.app.ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "Start fehlgeschlagen"
                        android.app.ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "Berechtigung geändert"
                        android.app.ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "Abhängiger Prozess beendet"
                        android.app.ApplicationExitInfo.REASON_FREEZER -> "Eingefroren (Energiesparen)"
                        android.app.ApplicationExitInfo.REASON_EXIT_SELF -> "Selbst beendet"
                        else -> "Sonstiges (${it.reason})"
                    },
                    "description" to (it.description ?: ""),
                    "importance" to it.importance,
                    "rssKb" to it.rss,
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    /** Mehrere Änderungen kurz hintereinander (App-Update) werden zu einer Meldung zusammengefasst. */
    private fun changed() {
        changeNotify?.let { ui.removeCallbacks(it) }
        val r = Runnable { channel?.invokeMethod("appsChanged", null) }
        changeNotify = r
        ui.postDelayed(r, 400)
    }

    /** Mehrere Meldungen kurz hintereinander (Titelwechsel) werden zu einer zusammengefasst. */
    private fun mediaChanged() {
        mediaNotify?.let { ui.removeCallbacks(it) }
        val r = Runnable { channel?.invokeMethod("media", null) }
        mediaNotify = r
        ui.postDelayed(r, 150)
    }

    fun register(engine: FlutterEngine) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/launcher")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "listApps" -> bg.execute {
                        val list = listApps()
                        ui.post { result.success(list) }
                    }
                    "icon" -> {
                        val pkg = call.argument<String>("package")!!
                        val cls = call.argument<String>("class")!!
                        val profile = (call.argument<Number>("profile") ?: 0).toLong()
                        val size = call.argument<Int>("size") ?: 144
                        val pack = call.argument<String>("pack") ?: ""
                        val ground = call.argument<Number>("ground")?.toInt() ?: FederStyle.GROUND
                        val ink = call.argument<Number>("ink")?.toInt() ?: FederStyle.INK
                        bg.execute {
                            val bytes = try { icon(pkg, cls, profile, size, pack, ground, ink) } catch (e: Throwable) { null }
                            ui.post { result.success(bytes) }
                        }
                    }
                    "iconPacks" -> bg.execute {
                        val list = try { iconPacks.installed() } catch (e: Throwable) { emptyList() }
                        ui.post { result.success(list) }
                    }
                    "launch" -> {
                        launch(call.argument<String>("package")!!, call.argument<String>("class")!!, (call.argument<Number>("profile") ?: 0).toLong())
                        result.success(null)
                    }
                    "netType" -> {
                        // wifi, cell, roaming, other oder none (nichts nutzbar)
                        val t = try {
                            val cm = activity.getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                            val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                            if (caps == null || !caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) ||
                                !caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED)) "none"
                            else if (caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI)) "wifi"
                            else if (caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR))
                                (if (caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)) "cell" else "roaming")
                            else "other"
                        } catch (e: Throwable) { "other" }
                        result.success(t)
                    }
                    "isOnline" -> {
                        // Echte Verbindung (vom System geprüft): Flugmodus, keine SIM, Roaming aus → false.
                        val online = try {
                            val cm = activity.getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                            val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                            caps != null && caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                                caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                        } catch (e: Throwable) { true }
                        result.success(online)
                    }
                    "playStore" -> {
                        val pkg = call.argument<String>("package")!!
                        val i = try {
                            Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg")).setPackage("com.android.vending")
                        } catch (e: Throwable) { null }
                        try {
                            activity.startActivity((i ?: Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$pkg"))).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (e: Throwable) {
                            activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$pkg")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        }
                        videoWindow()
                        result.success(null)
                    }
                    "launchFreeform" -> {
                        result.success(launchFreeform(call.argument<String>("package")!!, call.argument<String>("class")!!, (call.argument<Number>("profile") ?: 0).toLong()))
                    }
                    "appInfo" -> {
                        val user = userFor((call.argument<Number>("profile") ?: 0).toLong())
                        launcherApps.startAppDetailsActivity(
                            ComponentName(call.argument<String>("package")!!, call.argument<String>("class")!!), user, null, null,
                        )
                        result.success(null)
                    }
                    "uninstall" -> {
                        val i = Intent(Intent.ACTION_UNINSTALL_PACKAGE, Uri.parse("package:" + call.argument<String>("package")!!))
                            .putExtra(Intent.EXTRA_RETURN_RESULT, false)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        activity.startActivity(i)
                        result.success(null)
                    }
                    "homeState" -> result.success(homeState())
                    "setHomeEnabled" -> {
                        setHomeEnabled(call.argument<Boolean>("enabled") == true)
                        result.success(homeState())
                    }
                    "requestHome" -> {
                        requestHome()
                        result.success(null)
                    }
                    "openHomeSettings" -> {
                        activity.startActivity(Intent(Settings.ACTION_HOME_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(null)
                    }
                    "openCamera" -> {
                        // Kamera-App des Geräts (bei Samsung die Samsung-Kamera), im Foto-Modus.
                        try {
                            val camera = Intent(android.provider.MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            overVideo { activity.startActivity(camera) }
                            result.success(true)
                        } catch (e: android.content.ActivityNotFoundException) {
                            result.success(false)
                        }
                    }
                    "hideFromRecents" -> {
                        hideWanted = call.argument<Boolean>("on") ?: false
                        result.success(applyHide())
                    }
                    "exitReasons" -> result.success(exitReasons())
                    "badges" -> result.success(FederNotificationListener.counts)
                    "activeMessages" -> result.success(FederNotificationListener.instance?.snapshotMessages() ?: emptyList<Map<String, Any>>())
                    "dismissMessages" -> result.success(FederNotificationListener.instance?.dismissMessages() ?: 0)
                    "setPopupConfig" -> {
                        FederPopup.configure(
                            activity,
                            call.argument<List<String>>("kinds") ?: emptyList(),
                            call.argument<List<String>>("apps") ?: emptyList(),
                            call.argument<Boolean>("lockContent") ?: false,
                            call.argument<String>("look") ?: "",
                        )
                        result.success(null)
                    }
                    "takePopupState" -> {
                        result.success(mapOf("mail" to FederPopup.mailAction, "key" to FederPopup.mailKey, "mailShown" to FederPopup.mailShown, "deletes" to FederPopup.takeDeletes(activity)))
                        FederPopup.mailAction = null
                        FederPopup.mailKey = null
                        FederPopup.mailShown = false
                    }
                    "keepPopupMails" -> {
                        val keep = (call.arguments as? List<*>)?.filterIsInstance<String>()?.toHashSet() ?: hashSetOf<String>()
                        synchronized(FederPopup.queue) { FederPopup.queue.removeAll { it.mail != null && !keep.contains(it.mail) } }
                        result.success(null)
                    }
                    "canOverlay" -> result.success(android.provider.Settings.canDrawOverlays(activity))
                    "openOverlaySettings" -> {
                        activity.startActivity(
                            android.content.Intent(android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION, android.net.Uri.parse("package:" + activity.packageName)),
                        )
                        result.success(null)
                    }
                    "setMessageApps" -> {
                        FederNotificationListener.alertPackages = (call.argument<List<String>>("packages") ?: emptyList()).toSet()
                        result.success(null)
                    }
                    "mediaSessions" -> {
                        media.ensureStarted()
                        result.success(media.snapshot())
                    }
                    "mediaArt" -> result.success(media.art(call.argument<String>("package")!!))
                    "mediaControl" -> {
                        media.control(call.argument<String>("package")!!, call.argument<String>("action")!!)
                        result.success(null)
                    }
                    "notificationAccess" -> {
                        val enabled = Settings.Secure.getString(activity.contentResolver, "enabled_notification_listeners") ?: ""
                        result.success(enabled.contains(activity.packageName))
                    }
                    "openNotificationAccess" -> {
                        activity.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(null)
                    }
                    "openOwnAppInfo" -> {
                        activity.startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + activity.packageName))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }
                    "markReady" -> {
                        StartGuard.markReady(activity)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("launcher", e.message ?: e.toString(), null)
            }
        }
        FederNotificationListener.onChange = { m -> ui.post { channel?.invokeMethod("badges", m) } }
        FederNotificationListener.onMessage = { m -> ui.post { channel?.invokeMethod("message", m) } }
        if (!callbackRegistered) {
            callbackRegistered = true
            launcherApps.registerCallback(callback, ui)
        }
    }

    fun dispose() {
        FederNotificationListener.onChange = null
        FederNotificationListener.onMessage = null
        FederNotificationListener.alertPackages = emptySet()
        media.stop()
        if (callbackRegistered) {
            callbackRegistered = false
            try { launcherApps.unregisterCallback(callback) } catch (_: Throwable) {}
        }
    }

    /** Home-Taste oder Start über den Startbildschirm-Intent: Dart speichert und geht zur Startseite. */
    fun homePressed() {
        channel?.invokeMethod("homePressed", null)
    }

    private fun userFor(serial: Long): UserHandle =
        users.getUserForSerialNumber(serial) ?: android.os.Process.myUserHandle()

    private fun listApps(): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        for (user in users.userProfiles) {
            val serial = users.getSerialNumberForUser(user)
            val work = user != android.os.Process.myUserHandle()
            for (info in launcherApps.getActivityList(null, user)) {
                out.add(
                    mapOf(
                        "package" to info.componentName.packageName,
                        "class" to info.componentName.className,
                        "label" to info.label.toString(),
                        "profile" to serial,
                        "work" to work,
                    )
                )
            }
        }
        return out
    }

    private val iconDir by lazy { java.io.File(activity.cacheDir, "launcher-icons").also { it.mkdirs() } }

    /** Dateiname im Symbol-Zwischenspeicher; ändert sich mit dem Update-Zeitpunkt der App, damit neue Symbole nachgeladen werden. */
    private val iconPacks by lazy { IconPacks(activity) }

    private fun iconFile(pkg: String, cls: String, profile: Long, size: Int, updated: Long, pack: String): java.io.File {
        val id = (pkg + "/" + cls).hashCode().toUInt().toString(16) +
            if (pack.isEmpty()) "" else "_" + (pack + iconPacks.updated(pack)).hashCode().toUInt().toString(16)
        return java.io.File(iconDir, "${pkg.replace(Regex("[^A-Za-z0-9._-]"), "_")}-$id-$profile-$size-$updated.png")
    }

    private fun icon(pkg: String, cls: String, profile: Long, size: Int, pack: String, ground: Int, ink: Int): ByteArray? {
        val updated = try { activity.packageManager.getPackageInfo(pkg, 0).lastUpdateTime } catch (_: Throwable) { 0L }
        // Feder-Stil: je Farbmischung ein eigener Zwischenstand.
        val variant = if (pack == FederStyle.ID) "$pack${FederStyle.LOOK}:$ground:$ink" else pack
        val file = iconFile(pkg, cls, profile, size, updated, variant)
        // Zwischenspeicher auf dem Gerät: nach einem Neustart von Feder (z. B. nach „Alle Apps schließen“) erscheinen die Symbole sofort.
        try { if (file.isFile && file.length() > 0) return file.readBytes() } catch (_: Throwable) {}
        val user = userFor(profile)
        val info = launcherApps.getActivityList(pkg, user).firstOrNull { it.componentName.className == cls } ?: return null
        val own = when (pack) {
            "" -> null
            FederStyle.ID -> FederStyle.icon(activity.resources, info.getIcon(0), size, ground, ink)
            else -> iconPacks.icon(pack, pkg, cls)
        }
        val d = if (own != null) activity.packageManager.getUserBadgedIcon(own, user) else info.getBadgedIcon(0)
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        d.setBounds(0, 0, size, size)
        d.draw(c)
        val bos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, bos)
        bmp.recycle()
        val bytes = bos.toByteArray()
        try {
            // Ältere Stände dieses Symbols (vor einem App-Update) entfernen, dann schreiben (erst temporär, dann umbenennen).
            val prefix = file.name.substringBeforeLast('-') + "-"
            iconDir.listFiles()?.filter { it.name.startsWith(prefix) && it.name != file.name }?.forEach { it.delete() }
            val tmp = java.io.File(iconDir, file.name + ".tmp")
            tmp.writeBytes(bytes)
            tmp.renameTo(file)
        } catch (_: Throwable) {}
        return bytes
    }

    private fun launch(pkg: String, cls: String, profile: Long) {
        val user = userFor(profile)
        overVideo { launcherApps.startMainActivity(ComponentName(pkg, cls), user, null, null) }
    }

    private fun overVideo(start: () -> Unit) {
        val feder = activity as? MainActivity
        if (feder != null) feder.launchOverVideo(start) else start()
    }

    private fun videoWindow() = (activity as? MainActivity)?.videoWindowAfterLaunch()

    /** Fenstermodus (Freiform) über die versteckte Option; ohne Unterstützung startet die App normal und das Ergebnis ist false. */
    private fun launchFreeform(pkg: String, cls: String, profile: Long): String? {
        val user = userFor(profile)
        try {
            val m = activity.resources.displayMetrics
            val w = (m.widthPixels * 0.7).toInt()
            val h = (m.heightPixels * 0.7).toInt()
            val l = (m.widthPixels - w) / 2
            val t = (m.heightPixels - h) / 2
            val o = android.app.ActivityOptions.makeBasic()
            o.setLaunchBounds(android.graphics.Rect(l, t, l + w, t + h))
            // Zwei Wege: die versteckte Methode (oft gesperrt) und derselbe Wert direkt im Bündel.
            try {
                android.app.ActivityOptions::class.java.getMethod("setLaunchWindowingMode", Int::class.javaPrimitiveType).invoke(o, 5)
            } catch (_: Throwable) {}
            val options = o.toBundle()
            options.putInt("android.activity.windowingMode", 5)
            launcherApps.startMainActivity(ComponentName(pkg, cls), user, null, options)
            videoWindow()
            // Ohne dieses Systemmerkmal ignoriert Android den Fenstermodus; es wird in den Entwickleroptionen eingeschaltet.
            return if (activity.packageManager.hasSystemFeature("android.software.freeform_window_management")) null else "NOFEATURE"
        } catch (e: Throwable) {
            try { launch(pkg, cls, profile) } catch (_: Throwable) {}
            return e.javaClass.simpleName + (e.message?.let { ": " + it.take(120) } ?: "")
        }
    }

    private val aliasName get() = ComponentName(activity.packageName, "com.adilhanney.saber.HomeAlias")

    /** Ist Feder jetzt der eingestellte Standard-Startbildschirm? */
    fun isDefaultHome(): Boolean {
        val home = activity.packageManager.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), PackageManager.MATCH_DEFAULT_ONLY,
        )
        return home?.activityInfo?.packageName == activity.packageName
    }

    private fun homeState(): Map<String, Any?> {
        val pm = activity.packageManager
        val enabled = pm.getComponentEnabledSetting(aliasName) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        val isDefault = isDefaultHome()
        return mapOf("enabled" to enabled, "isDefault" to isDefault, "sdk" to Build.VERSION.SDK_INT)
    }

    private fun setHomeEnabled(on: Boolean) {
        activity.packageManager.setComponentEnabledSetting(
            aliasName,
            if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
    }

    private fun requestHome() {
        if (Build.VERSION.SDK_INT >= 29) {
            val rm = activity.getSystemService(RoleManager::class.java)
            if (rm.isRoleAvailable(RoleManager.ROLE_HOME) && !rm.isRoleHeld(RoleManager.ROLE_HOME)) {
                activity.startActivityForResult(rm.createRequestRoleIntent(RoleManager.ROLE_HOME), 4711)
                return
            }
        }
        activity.startActivity(Intent(Settings.ACTION_HOME_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

/**
 * Absturzsicherung: Jeder Start über den Startbildschirm-Intent zählt als Versuch, bis Dart „bereit“ meldet.
 * Drei Fehlversuche innerhalb von 60 s: beim nächsten Mal startet der Notfall-Startbildschirm.
 * Das läuft vor Flutter und greift deshalb auch, wenn Flutter beim Start abstürzt.
 */
object StartGuard {
    /** In diesem Prozess hat Dart schon „bereit“ gemeldet: weitere Home-Drücke zählen nicht als Fehlversuch. */
    @Volatile var ready = false

    private const val PREFS = "feder_start_guard"
    private const val KEY = "attempts"
    private const val WINDOW_MS = 60_000L
    private const val LIMIT = 3

    private fun prefs(c: android.content.Context) = c.getSharedPreferences(PREFS, android.content.Context.MODE_PRIVATE)

    private fun recent(c: android.content.Context, now: Long): List<Long> =
        (prefs(c).getString(KEY, "") ?: "").split(',').mapNotNull { it.toLongOrNull() }.filter { now - it in 0..WINDOW_MS }

    /** Registriert einen Startversuch und sagt, ob der Notfall-Startbildschirm drankommt. */
    fun attemptAndShouldRescue(c: android.content.Context, now: Long = System.currentTimeMillis()): Boolean {
        val list = recent(c, now)
        val tripped = list.size >= LIMIT
        if (!tripped) prefs(c).edit().putString(KEY, (list + now).joinToString(",")).apply()
        return tripped
    }

    fun markReady(c: android.content.Context) {
        ready = true
        prefs(c).edit().remove(KEY).apply()
    }
}
