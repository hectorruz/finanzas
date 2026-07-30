package com.example.finanzas.update

/** Decisión pura para no consultar GitHub en cada arranque o reanudación. */
object CadenciaActualizaciones {
    const val EXITO_MS = 24L * 60 * 60 * 1000
    const val ERROR_MS = 6L * 60 * 60 * 1000

    fun toca(nowMs: Long, ultimaMs: Long, fase: String?): Boolean {
        val intervalo = if (fase == "error") ERROR_MS else EXITO_MS
        return ultimaMs <= 0 || nowMs - ultimaMs >= intervalo
    }
}
