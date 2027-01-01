package app.readora.readora

import android.app.Activity
import android.app.ActivityManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.lang.ref.WeakReference

/**
 * Installs new versions of this app for lib/core/services/app_updater.dart. Android itself
 * refuses a file that isn't signed with the same key. On Android 12 and newer it can go
 * without a question.
 */
object AppUpdates {
    private const val TAG = "AppUpdates"
    private const val QUIET = "quiet"
    private const val TRIED = "tried"
    private const val JOB = 0x75706474
    private var window = WeakReference<Activity>(null)
    private var channel: MethodChannel? = null

    /** Called from MainActivity.configureFlutterEngine. */
    fun attach(activity: Activity, engine: FlutterEngine) {
        window = WeakReference(activity)
        val context = activity.applicationContext
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "app_updates").apply {
            setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "install" -> result.success(install(context, File(call.argument<String>("path")!!), false))
                        "installLater" -> {
                            later(context, call.argument("path")!!, call.argument("version")!!, call.argument<Int>("seconds")!!)
                            result.success(null)
                        }
                        "cancel" -> {
                            context.getSystemService(JobScheduler::class.java).cancel(JOB)
                            result.success(null)
                        }
                        "allow" -> {
                            activity.startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:${context.packageName}")
                                )
                            )
                            result.success(null)
                        }
                        "open" -> {
                            activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url"))))
                            result.success(null)
                        }
                        "unmetered" -> result.success(
                            !context.getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered
                        )
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    Log.w(TAG, call.method, e)
                    result.error("failed", e.message, null)
                    if (call.method == "install") failed()
                }
            }
        }
    }

    private fun failed() {
        channel?.invokeMethod("failed", null)
    }

    private fun prefs(context: Context) = context.getSharedPreferences("app_updates", Context.MODE_PRIVATE)

    /** Installs when the app was not used for some time. Each version is tried once. */
    private fun later(context: Context, path: String, version: String, seconds: Int) {
        if (Build.VERSION.SDK_INT < 31 || prefs(context).getString(TRIED, null) == version) return
        val wait = seconds * 1000L
        context.getSystemService(JobScheduler::class.java).schedule(
            JobInfo.Builder(JOB, ComponentName(context, Job::class.java))
                .setMinimumLatency(wait)
                .setOverrideDeadline(wait * 3)
                .setExtras(PersistableBundle().apply {
                    putString("path", path)
                    putString("version", version)
                })
                .build()
        )
    }

    /** Another app's page on top of this one, such as a file picker, belongs to work in progress. */
    private fun inUse(context: Context): Boolean {
        val state = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(state)
        if (state.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE) return true
        return context.getSystemService(ActivityManager::class.java).appTasks.any {
            val top = it.taskInfo?.topActivity
            top != null && top.packageName != context.packageName
        }
    }

    private fun install(context: Context, file: File, quiet: Boolean): String {
        if (Build.VERSION.SDK_INT >= 26 && !context.packageManager.canRequestPackageInstalls()) return "ask"
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(context.packageName)
        params.setSize(file.length())
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                session.openWrite("update.apk", 0, file.length()).use { out ->
                    file.inputStream().use { it.copyTo(out) }
                    session.fsync(out)
                }
                // Android adds the result to this intent, so it has to be mutable.
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val done = PendingIntent.getBroadcast(
                    context, id, Intent(context, Result::class.java).putExtra(QUIET, quiet), flags
                )
                session.commit(done.intentSender)
            }
        } catch (e: Exception) {
            installer.abandonSession(id)
            throw e
        }
        return "started"
    }

    class Job : JobService() {
        override fun onStartJob(params: JobParameters): Boolean {
            val file = File(params.extras.getString("path") ?: return false)
            if (inUse(this) || !file.exists()) return false
            Thread {
                try {
                    if (install(applicationContext, file, true) == "started") {
                        prefs(this).edit().putString(TRIED, params.extras.getString("version")).apply()
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "job", e)
                }
                jobFinished(params, false)
            }.start()
            return true
        }

        override fun onStopJob(params: JobParameters) = false
    }

    class Result : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
                PackageInstaller.STATUS_SUCCESS -> {}
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    val confirm = if (Build.VERSION.SDK_INT >= 33) {
                        intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(Intent.EXTRA_INTENT)
                    }
                    val activity = window.get()
                    // In the background, nobody expects the question. The app still offers the update.
                    if (activity != null && confirm != null && !intent.getBooleanExtra(QUIET, false)) {
                        activity.startActivity(confirm)
                    } else {
                        try {
                            context.packageManager.packageInstaller.abandonSession(
                                intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, 0)
                            )
                        } catch (e: Exception) {
                            Log.w(TAG, "abandon", e)
                        }
                    }
                }
                // The person chose Cancel, or this class gave it up above.
                PackageInstaller.STATUS_FAILURE_ABORTED -> {}
                else -> {
                    Log.w(TAG, "$status ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
                    failed()
                }
            }
        }
    }
}
