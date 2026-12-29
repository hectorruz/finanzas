package com.example.finanzas.update

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VersionSemanticaTest {
    @Test
    fun betaInstaladaSeOrdenaAntesDeSuEstable() {
        val beta = VersionSemantica.instalada("1.8.0-beta.2")!!
        assertEquals("1.8.0-beta.2", beta.toString())
        assertTrue(beta > VersionSemantica.instalada("1.7.1")!!)
        assertTrue(beta < VersionSemantica.instalada("1.8.0-beta.10")!!)
        assertTrue(beta < VersionSemantica.parse("v1.8.0")!!)
        for (numero in listOf("0", "01", "-1", "1.2", "99999999999")) {
            assertNull(VersionSemantica.instalada("1.8.0-beta.$numero"))
        }
        assertNull(VersionSemantica.instalada("1.8.0-rc.1"))
    }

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
                    notas = "- Cambios de la versión estable",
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
        assertEquals("- Cambios de la versión estable", selected?.notas)
    }

    @Test
    fun `lee las notas de GitHub y acepta releases sin notas`() {
        val releases = ClienteReleasesGithub.parsear(
            """[
              {"tag_name":"v1.2.0","body":"- Cambios de la versión"},
              {"tag_name":"v1.1.0","body":null},
              {"tag_name":"v1.0.0"}
            ]""",
        )
        assertEquals(listOf("- Cambios de la versión", "", ""), releases.map { it.notas })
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
    fun `una descarga completa se verifica aunque no llegue el aviso de Android`() {
        assertEquals(
            PasoDescarga.VERIFICAR,
            MotorEstadoActualizacion.siguientePaso(EstadoDescarga.COMPLETA),
        )
    }

    @Test
    fun `los estados pendientes y los fallos conservan su siguiente paso`() {
        assertEquals(
            PasoDescarga.ESPERAR_RED,
            MotorEstadoActualizacion.siguientePaso(EstadoDescarga.PENDIENTE),
        )
        assertEquals(
            PasoDescarga.SEGUIR_DESCARGANDO,
            MotorEstadoActualizacion.siguientePaso(EstadoDescarga.EN_CURSO),
        )
        assertEquals(
            PasoDescarga.INFORMAR_FALLO,
            MotorEstadoActualizacion.siguientePaso(EstadoDescarga.ERROR),
        )
        assertEquals(
            PasoDescarga.INFORMAR_FALLO,
            MotorEstadoActualizacion.siguientePaso(EstadoDescarga.AUSENTE),
        )
    }
}
