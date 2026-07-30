package com.example.finanzas.update

enum class EstadoDescarga {
    PENDIENTE,
    EN_CURSO,
    COMPLETA,
    ERROR,
    AUSENTE,
}

/** Decisiones puras para poder reconstruir el estado tras morir el proceso. */
object MotorEstadoActualizacion {
    fun debeEncolar(
        versionGuardada: String?,
        versionNueva: VersionSemantica,
        fase: String?,
    ): Boolean =
        versionGuardada != versionNueva.toString() ||
            fase !in setOf("esperando_wifi", "descargando", "lista")

    fun faseDescargas(estados: List<EstadoDescarga>): String? {
        if (estados.any { it == EstadoDescarga.ERROR }) return "error"
        if (estados.any { it == EstadoDescarga.EN_CURSO } ||
            estados.count { it == EstadoDescarga.COMPLETA } == 1
        ) {
            return "descargando"
        }
        if (estados.any { it == EstadoDescarga.PENDIENTE }) return "esperando_wifi"
        return null
    }
}
