package com.example.finanzas.update

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VersionSemanticaTest {
    @Test
    fun `acepta tags estables con componentes de varias cifras`() {
        assertEquals(VersionSemantica(1, 10, 23), VersionSemantica.parse("v1.10.23"))
        assertTrue(VersionSemantica.parse("1.9.10")!! > VersionSemantica.parse("1.9.9")!!)
    }

    @Test
    fun `rechaza prereleases y ceros a la izquierda`() {
        assertNull(VersionSemantica.parse("v1.0.0-beta.1"))
        assertNull(VersionSemantica.parse("v1.01.0"))
        assertNull(VersionSemantica.parse("build-abc"))
    }

    @Test
    fun `elige la release estable mas alta con ambos apk y digest`() {
        fun asset(name: String) = ActivoRelease(
            name,
            "https://example/$name",
            "sha256:${"a".repeat(64)}",
            10,
        )
        val selected = SelectorRelease.seleccionar(
            listOf(
                ReleaseGithub("build-abc", false, false, emptyList()),
                ReleaseGithub(
                    "v1.9.10",
                    false,
                    false,
                    listOf(asset("finanzas-v1.9.10.apk"), asset("finanzas-wear-v1.9.10.apk")),
                ),
                ReleaseGithub(
                    "v2.0.0",
                    false,
                    true,
                    listOf(asset("finanzas-v2.0.0.apk"), asset("finanzas-wear-v2.0.0.apk")),
                ),
            ),
        )
        assertEquals(VersionSemantica(1, 9, 10), selected?.version)
    }

    @Test
    fun `la cadencia normal es diaria y un error reintenta a las seis horas`() {
        val hour = 60L * 60 * 1000
        assertTrue(CadenciaActualizaciones.toca(24 * hour, 0, "actualizada"))
        assertTrue(CadenciaActualizaciones.toca(24 * hour, 18 * hour, "error"))
        assertTrue(!CadenciaActualizaciones.toca(24 * hour, 19 * hour, "error"))
        assertTrue(!CadenciaActualizaciones.toca(24 * hour, 1 * hour, "actualizada"))
    }

    @Test
    fun `un trabajo programado consulta aunque android lo adelante`() {
        val hour = 60L * 60 * 1000
        assertTrue(
            CadenciaActualizaciones.debeComprobar(
                forzar = true,
                nowMs = 24 * hour,
                ultimaMs = hour,
                fase = "actualizada",
            ),
        )
        assertTrue(
            !CadenciaActualizaciones.debeComprobar(
                forzar = false,
                nowMs = 24 * hour,
                ultimaMs = hour,
                fase = "actualizada",
            ),
        )
    }

    @Test
    fun `deduplica una versión pendiente y reintenta después de un error`() {
        val version = VersionSemantica(1, 0, 1)
        assertTrue(
            !MotorEstadoActualizacion.debeEncolar(
                "1.0.1",
                version,
                "esperando_wifi",
            ),
        )
        assertTrue(MotorEstadoActualizacion.debeEncolar("1.0.1", version, "error"))
        assertTrue(MotorEstadoActualizacion.debeEncolar("1.0.0", version, "lista"))
    }

    @Test
    fun `reconstruye espera wifi descarga y fallo desde DownloadManager`() {
        assertEquals(
            "esperando_wifi",
            MotorEstadoActualizacion.faseDescargas(
                listOf(EstadoDescarga.PENDIENTE, EstadoDescarga.PENDIENTE),
            ),
        )
        assertEquals(
            "descargando",
            MotorEstadoActualizacion.faseDescargas(
                listOf(EstadoDescarga.COMPLETA, EstadoDescarga.EN_CURSO),
            ),
        )
        assertEquals(
            "error",
            MotorEstadoActualizacion.faseDescargas(
                listOf(EstadoDescarga.ERROR, EstadoDescarga.PENDIENTE),
            ),
        )
    }
}
