package com.yueji.android.preview

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.LocalTime

data class Appearance(val mode: String = "system", val animations: Boolean = true,
    val daylight: Boolean = true, val sounds: Boolean = true, val haptics: Boolean = true,
    val hiddenAmounts: Boolean = false)
val LocalAppearance = staticCompositionLocalOf { Appearance() }
fun appearancePreferences(context: Context): SharedPreferences = context.getSharedPreferences("appearance", Context.MODE_PRIVATE)
private fun SharedPreferences.appearance() = Appearance(getString("mode", "system") ?: "system",
    getBoolean("animations", true), getBoolean("daylight", true), getBoolean("sounds", true),
    getBoolean("haptics", true), getBoolean("hiddenAmounts", false))

@Composable fun YueJiTheme(content: @Composable () -> Unit) {
    val context = LocalContext.current
    val prefs = remember(context) { appearancePreferences(context) }
    var appearance by remember { mutableStateOf(prefs.appearance()) }
    DisposableEffect(prefs) {
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ -> appearance = prefs.appearance() }
        prefs.registerOnSharedPreferenceChangeListener(listener)
        onDispose { prefs.unregisterOnSharedPreferenceChangeListener(listener) }
    }
    val dark = when (appearance.mode) { "dark" -> true; "light" -> false; else -> isSystemInDarkTheme() }
    SideEffect {
        (context as? android.app.Activity)?.window?.let { window ->
            androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).apply {
                isAppearanceLightStatusBars = !dark; isAppearanceLightNavigationBars = !dark
            }
        }
    }
    val colors = if (dark) darkColorScheme(primary = Color(0xFFA8C7FA), onPrimary = Color(0xFF062E6F),
        primaryContainer = Color(0xFF23477C), onPrimaryContainer = Color(0xFFD6E3FF),
        background = Color(0xFF10141C), onBackground = Color(0xFFE1E2EB), surface = Color(0xFF10141C), onSurface = Color(0xFFE1E2EB),
        surfaceVariant = Color(0xFF424753), onSurfaceVariant = Color(0xFFC2C6D3), secondaryContainer = Color(0xFF3B475F),
        onSecondaryContainer = Color(0xFFD8E3FF), error = Color(0xFFFFB4AB),
        surfaceContainer = Color(0xFF1C2029), surfaceContainerHighest = Color(0xFF31353F), surfaceContainerLow = Color(0xFF181C24))
    else lightColorScheme(primary = Color(0xFF245EA6), onPrimary = Color.White,
        primaryContainer = Color(0xFFD6E3FF), onPrimaryContainer = Color(0xFF0B2B55),
        background = Color(0xFFF8F9FF), onBackground = Color(0xFF191C24), surface = Color(0xFFF8F9FF), onSurface = Color(0xFF191C24),
        surfaceVariant = Color(0xFFE0E5F1), onSurfaceVariant = Color(0xFF434752), secondaryContainer = Color(0xFFDCE6FA),
        onSecondaryContainer = Color(0xFF172C48), error = Color(0xFFBA1A1A),
        surfaceContainer = Color(0xFFECF0FA), surfaceContainerHighest = Color(0xFFE1E6F0), surfaceContainerLow = Color(0xFFF0F3FC))
    val typography = Typography().let { it.copy(headlineLarge = it.headlineLarge.copy(fontWeight = FontWeight.Bold),
        headlineMedium = it.headlineMedium.copy(fontWeight = FontWeight.Bold), titleLarge = it.titleLarge.copy(fontWeight = FontWeight.SemiBold)) }
    CompositionLocalProvider(LocalAppearance provides appearance) {
        MaterialTheme(colorScheme = colors, typography = typography,
            shapes = Shapes(medium = RoundedCornerShape(20.dp), large = RoundedCornerShape(26.dp), extraLarge = RoundedCornerShape(32.dp)), content = content)
    }
}

/** Same local-time palette interpolation as Views.swift / DaylightPalette. */
fun daylightColor(hour: Double, tab: Int, layer: Int): Color {
    val anchors = listOf(doubleArrayOf(.34,.30,.72), doubleArrayOf(.96,.59,.43), doubleArrayOf(.36,.72,.88), doubleArrayOf(.84,.42,.60), doubleArrayOf(.34,.30,.72))
    val wrapped = ((hour % 24) + 24) % 24
    val segment = (wrapped / 6).toInt(); val progress = wrapped / 6 - segment
    val blend = progress * progress * (3 - 2 * progress); val shift = tab.coerceIn(0,4) * .025
    val rgb = (0..2).map { anchors[segment][it] + (anchors[segment + 1][it] - anchors[segment][it]) * blend }
    return Color((rgb[0] + shift).coerceIn(0.0,1.0).toFloat(), (rgb[1] + layer * .05).coerceIn(0.0,1.0).toFloat(), (rgb[2] - shift).coerceIn(0.0,1.0).toFloat())
}

@Composable fun AmbientBackground(tab: Int) {
    val enabled = LocalAppearance.current.daylight
    val dark = MaterialTheme.colorScheme.background.red < .2f
    // No perpetual animation or background timer. Re-evaluate when the visible tab changes.
    val time = remember(tab, enabled) { LocalTime.now() }
    val hour = time.hour + time.minute / 60.0
    Canvas(Modifier.fillMaxSize()) {
        if (enabled) {
            val centers = listOf(Offset(size.width * .92f, size.height * .06f), Offset(size.width * .02f, size.height * .34f), Offset(size.width, size.height * .7f))
            val strengths = if (dark) listOf(.12f,.08f,.06f) else listOf(.06f,.04f,.03f)
            centers.forEachIndexed { index, center ->
                val radius = size.width * (if (index == 0) .5f else .45f)
                drawCircle(Brush.radialGradient(listOf(daylightColor(hour,tab,index).copy(alpha = strengths[index]), Color.Transparent), center, radius), radius, center)
            }
        }
    }
}

@Composable fun AppearancePage(close: () -> Unit) {
    val prefs = appearancePreferences(LocalContext.current); val appearance = LocalAppearance.current
    EditPage("外观与反馈", false, close) {
        Choice("外观", appearance.mode, listOf("system" to "跟随系统", "light" to "浅色", "dark" to "深色")) { prefs.edit().putString("mode", it).apply() }
        Toggle("日光背景", appearance.daylight) { prefs.edit().putBoolean("daylight", it).apply() }
        Toggle("动画", appearance.animations) { prefs.edit().putBoolean("animations", it).apply() }
        Toggle("应用内声音", appearance.sounds) { prefs.edit().putBoolean("sounds", it).apply() }
        Toggle("触感反馈", appearance.haptics) { prefs.edit().putBoolean("haptics", it).apply() }
        Toggle("隐藏概览金额", appearance.hiddenAmounts) { prefs.edit().putBoolean("hiddenAmounts", it).apply() }
        Text("声音遵循静音与勿扰设置。系统关闭动画时，不播放切换动画。", style = MaterialTheme.typography.bodySmall)
    }
}
