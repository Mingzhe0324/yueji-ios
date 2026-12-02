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
    val colors = if (dark) darkColorScheme(primary = Color(0xFF0A84FF), onPrimary = Color.White,
        background = Color.Black, onBackground = Color.White, surface = Color(0xFF1C1C1E), onSurface = Color.White,
        surfaceVariant = Color(0xFF2C2C2E), onSurfaceVariant = Color(0xFFAEAEB2), secondaryContainer = Color(0xFF333336),
        onSecondaryContainer = Color.White, error = Color(0xFFFF453A),
        surfaceContainer = Color(0xFF1C1C1E), surfaceContainerHighest = Color(0xFF1C1C1E), surfaceContainerLow = Color(0xFF1C1C1E))
    else lightColorScheme(primary = Color(0xFF0088FF), onPrimary = Color.White,
        background = Color(0xFFF2F2F7), onBackground = Color.Black, surface = Color.White, onSurface = Color.Black,
        surfaceVariant = Color(0xFFE5E5EA), onSurfaceVariant = Color(0xFF636366), secondaryContainer = Color(0xFFE5E5EA),
        onSecondaryContainer = Color.Black, error = Color(0xFFFF3B30),
        surfaceContainer = Color.White, surfaceContainerHighest = Color.White, surfaceContainerLow = Color.White)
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
    val dark = MaterialTheme.colorScheme.background == Color.Black
    // No perpetual animation or background timer. Re-evaluate when the visible tab changes.
    val time = remember(tab, enabled) { LocalTime.now() }
    val hour = time.hour + time.minute / 60.0
    Canvas(Modifier.fillMaxSize()) {
        if (enabled) {
            val centers = listOf(Offset(size.width * .92f, size.height * .06f), Offset(size.width * .02f, size.height * .34f), Offset(size.width, size.height * .7f))
            val strengths = if (dark) listOf(.42f,.26f,.24f) else listOf(.16f,.12f,.14f)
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
