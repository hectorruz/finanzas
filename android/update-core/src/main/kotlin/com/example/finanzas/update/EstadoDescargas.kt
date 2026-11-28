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
    fun faseDescargaMovil(estado: EstadoDescarga): String = when (estado) {
        EstadoDescarga.PENDIENTE -> "esperando_wifi"
        // Completa en DownloadManager solo indica que ya se puede verificar.
        EstadoDescarga.EN_CURSO, EstadoDescarga.COMPLETA -> "descargando"
        EstadoDescarga.ERROR, EstadoDescarga.AUSENTE -> "error"
    }
}
