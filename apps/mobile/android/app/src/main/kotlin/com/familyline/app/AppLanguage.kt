package com.familyline.app

import android.content.Context
import android.content.res.Configuration
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * The language picked in the app, for the ringing screen and notifications,
 * which appear without Dart. Until someone picks one, the phone's own is used.
 */
object AppLanguage {
    private const val LANGUAGE = "language"

    fun attach(app: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "familyline/language").setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> result.success(picked(app))
                "set" -> {
                    preferences(app).edit().putString(LANGUAGE, call.arguments as String).apply()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A context whose strings are in the app's language. */
    fun words(context: Context): Context {
        val language = picked(context) ?: return context
        val config = Configuration(context.resources.configuration)
        config.setLocale(Locale.forLanguageTag(language))
        return context.createConfigurationContext(config)
    }

    private fun picked(context: Context): String? = preferences(context).getString(LANGUAGE, null)

    private fun preferences(context: Context) =
        context.getSharedPreferences("app_language", Context.MODE_PRIVATE)
}
