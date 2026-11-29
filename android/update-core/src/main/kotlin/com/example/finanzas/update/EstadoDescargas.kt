package com.example.finanzas.update

enum class EstadoDescarga {
    PENDIENTE,
    EN_CURSO,
    COMPLETA,
    ERROR,
    AUSENTE,
}

enum class PasoDescarga {
    ESPERAR_RED,
    SEGUIR_DESCARGANDO,
    VERIFICAR,
    INFORMAR_FALLO,
}

/** Decisiones puras para poder reconstruir el estado tras morir el proceso. */
object MotorEstadoActualizacion {
    fun siguientePaso(estado: EstadoDescarga): PasoDescarga = when (estado) {
        EstadoDescarga.PENDIENTE -> PasoDescarga.ESPERAR_RED
        EstadoDescarga.EN_CURSO -> PasoDescarga.SEGUIR_DESCARGANDO
        EstadoDescarga.COMPLETA -> PasoDescarga.VERIFICAR
        EstadoDescarga.ERROR, EstadoDescarga.AUSENTE -> PasoDescarga.INFORMAR_FALLO
    }

    fun movilEnDescarga(fase: String?) =
        fase == "en_espera" || fase == "descargando" || fase == "esperando_wifi"
}
