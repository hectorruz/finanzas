package com.example.finanzas.update

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ValidadorApkTest {
    private val instalada = MetadatosApk(
        paquete = "com.example.finanzas",
        version = "1.0.0",
        versionCode = 10_000,
        requiereWatch = false,
        firmas = setOf("firma"),
    )

    @Test
    fun `acepta una actualización móvil coherente`() {
        val resultado = validar(
            instalada.copy(
                version = "1.0.1",
                versionCode = 10_001,
            ),
        )

        assertTrue(resultado.valido)
    }

    @Test
    fun `el móvil actualizado puede enviar la misma release al reloj`() {
        val version = VersionSemantica(1, 0, 1)
        val movil = instalada.copy(version = version.toString(), versionCode = 10_001)
        val wear = movil.copy(requiereWatch = true, versionCode = 110_001)

        assertTrue(ValidadorApk.validarMetadatos(movil, wear, version, paraWear = true).valido)
        assertEquals(
            "La actualización no es posterior a la instalada",
            ValidadorApk.validarMetadatos(
                wear, wear.copy(versionCode = 110_002), version, paraWear = true,
            ).mensaje,
        )
    }

    @Test
    fun `rechaza paquete firma versión y versionCode incorrectos`() {
        val casos = listOf(
            instalada.copy(
                paquete = "com.example.otra",
                version = "1.0.1",
                versionCode = 10_001,
            ) to "otro paquete",
            instalada.copy(
                version = "1.0.1",
                versionCode = 10_001,
                firmas = setOf("otra"),
            ) to "firma",
            instalada.copy(
                version = "1.0.2",
                versionCode = 10_001,
            ) to "versión interna",
            instalada.copy(
                version = "1.0.1",
                versionCode = 10_000,
            ) to "versionCode",
        )

        for ((descargada, mensaje) in casos) {
            val resultado = validar(descargada)
            assertTrue(resultado.mensaje.contains(mensaje))
        }
    }

    @Test
    fun `exige el form factor que corresponde`() {
        val wear = instalada.copy(
            version = "1.0.1",
            versionCode = 110_001,
            requiereWatch = true,
        )

        assertEquals(
            "Se recibió el APK del reloj en el móvil",
            validar(wear).mensaje,
        )
        assertTrue(
            ValidadorApk.validarMetadatos(
                instalada = instalada.copy(requiereWatch = true),
                descargada = wear,
                versionEsperada = VersionSemantica(1, 0, 1),
                paraWear = true,
            ).valido,
        )
    }

    @Test
    fun `calcula el digest sha256 completo del archivo`() {
        val archivo = File.createTempFile("finanzas-apk-", ".bin")
        try {
            archivo.writeText("abc")
            assertEquals(
                "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
                ValidadorApk.sha256(archivo),
            )
        } finally {
            archivo.delete()
        }
    }

    @Test
    fun deBetaAEstableExigeUnaCompilacionPosteriorEnMovilYReloj() {
        for (wear in listOf(false, true)) {
            val beta = instalada.copy(
                version = "1.8.0-beta.1",
                versionCode = if (wear) 110_015 else 10_015,
                requiereWatch = wear,
            )
            val estable = beta.copy(version = "1.8.0")
            val version = VersionSemantica(1, 8, 0)
            assertTrue(!ValidadorApk.validarMetadatos(beta, estable, version, wear).valido)
            val siguiente = estable.copy(versionCode = beta.versionCode + 1)
            assertTrue(ValidadorApk.validarMetadatos(beta, siguiente, version, wear).valido)
        }
    }

    private fun validar(descargada: MetadatosApk): ResultadoValidacion =
        ValidadorApk.validarMetadatos(
            instalada = instalada,
            descargada = descargada,
            versionEsperada = VersionSemantica(1, 0, 1),
            paraWear = false,
        )
}
