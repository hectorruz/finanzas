package com.example.finanzas.update

import android.content.Context

/**
 * Estado estrictamente local del dispositivo. No entra en Isar, sincronización
 * ni copias de seguridad.
 */
object AlmacenActualizaciones {
    private const val NOMBRE = "actualizaciones_github"

    fun preferencias(context: Context) =
        context.getSharedPreferences(NOMBRE, Context.MODE_PRIVATE)

    fun estado(context: Context): Map<String, Any?> {
        val p = preferencias(context)
        return mapOf(
            "fase" to p.getString("fase", "actualizada"),
            "versionDisponible" to p.getString("version", null),
            "ultimaComprobacion" to p.getLong("ultima_comprobacion", 0L)
                .takeIf { it > 0 },
            "mensaje" to p.getString("mensaje", null),
            "rutaPendiente" to p.getString("ruta_movil", null),
        )
    }

    fun guardarEstado(
        context: Context,
        fase: String,
        version: String? = null,
        mensaje: String? = null,
        comprobadoAhora: Boolean = false,
    ) {
        preferencias(context).edit()
            .putString("fase", fase)
            .putString("version", version)
            .putString("mensaje", mensaje)
            .apply {
                if (comprobadoAhora) {
                    putLong("ultima_comprobacion", System.currentTimeMillis())
                }
            }
            .apply()
    }
}
