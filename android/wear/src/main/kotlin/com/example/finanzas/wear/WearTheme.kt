package com.example.finanzas.wear

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.wear.compose.material3.ColorScheme
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.dynamicColorScheme

/**
 * Lleva al reloj el color semilla y el modo AMOLED del móvil.
 *
 * Wear Material 3 usa siempre una base oscura, adecuada para OLED. Cuando el
 * móvil usa Material You se conserva la armonía dinámica del reloj, pero el
 * acento principal se fuerza a la semilla sincronizada para que Finanzas
 * mantenga la misma identidad en ambos dispositivos.
 */
@Composable
fun FinanzasWearTheme(
    appearance: WearAppearance,
    content: @Composable () -> Unit,
) {
    val context = LocalContext.current
    val scheme = remember(appearance, context) {
        syncedColorScheme(
            base = if (appearance.dynamicColor) {
                dynamicColorScheme(context) ?: ColorScheme()
            } else {
                ColorScheme()
            },
            appearance = appearance,
        )
    }
    MaterialTheme(colorScheme = scheme, content = content)
}

private fun syncedColorScheme(
    base: ColorScheme,
    appearance: WearAppearance,
): ColorScheme {
    val seed = Color(appearance.seedColorValue.toInt())
    // En fondo oscuro el tono de acento necesita algo más de luminancia que
    // la semilla original, igual que el esquema oscuro de Material 3 móvil.
    val primary = if (seed.luminance() < 0.42f) {
        lerp(seed, Color.White, 0.28f)
    } else {
        seed
    }
    val primaryDim = lerp(primary, Color.Black, 0.14f)
    val primaryContainer = lerp(seed, Color.Black, 0.52f)
    val onPrimary = contrastingText(primary)
    val onPrimaryContainer = contrastingText(primaryContainer)
    val surfaceLow = if (appearance.amoled) Color(0xFF0A0A0A) else base.surfaceContainerLow
    val surface = if (appearance.amoled) Color(0xFF111111) else base.surfaceContainer
    val surfaceHigh = if (appearance.amoled) Color(0xFF1C1C1C) else base.surfaceContainerHigh

    return base.copy(
        primary = primary,
        primaryDim = primaryDim,
        primaryContainer = primaryContainer,
        onPrimary = onPrimary,
        onPrimaryContainer = onPrimaryContainer,
        secondary = primary,
        secondaryDim = primaryDim,
        secondaryContainer = primaryContainer,
        onSecondary = onPrimary,
        onSecondaryContainer = onPrimaryContainer,
        surfaceContainerLow = surfaceLow,
        surfaceContainer = surface,
        surfaceContainerHigh = surfaceHigh,
        background = if (appearance.amoled) Color.Black else base.background,
        onBackground = base.onBackground,
    )
}

private fun contrastingText(background: Color): Color =
    if (background.luminance() > 0.45f) Color.Black else Color.White
