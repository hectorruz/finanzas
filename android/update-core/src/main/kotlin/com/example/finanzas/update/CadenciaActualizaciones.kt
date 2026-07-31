package com.example.finanzas.update

/** Decisión pura para no consultar GitHub en cada arranque o reanudación. */
object CadenciaActualizaciones {
    const val EXITO_MS = 24L * 60 * 60 * 1000
    const val ERROR_MS = 6L * 60 * 60 * 1000

    /**
     * Los trabajos periódicos y las búsquedas manuales ya tienen su propia
     * cadencia, por lo que deben consultar aunque Android los adelante unos
     * minutos. Los disparos oportunistas sí respetan el último resultado.
     */
    fun debeComprobar(
        forzar: Boolean,
        nowMs: Long,
        ultimaMs: Long,
        fase: String?,
    ): Boolean = forzar || toca(nowMs, ultimaMs, fase)

    fun toca(nowMs: Long, ultimaMs: Long, fase: String?): Boolean {
        val intervalo = if (fase == "error") ERROR_MS else EXITO_MS
        return ultimaMs <= 0 || nowMs - ultimaMs >= intervalo
    }
}
